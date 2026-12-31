// KA42-A secondary cache. Each 8-byte line is accessible through
// the data and tag windows as well as by physical RAM address.
module ka42_cache (
    input wire clk, reset, valid, write,
    input wire [31:0] address, wdata,
    input wire [1:0] size,
    output wire ready, waiting,
    output wire [31:0] rdata,
    output reg enabled, force_parity,
    input wire [63:0] ram_line,
    input wire dma_store, dma_cross,
    input wire [11:0] dma_index,
    output wire [63:0] read_line
);
    reg [31:0] lo[0:4095], hi[0:4095];
    reg [11:0] tag_lo[0:4095], tag_hi[0:4095];
    integer i;
    initial for (i=0;i<4096;i=i+1) begin
        tag_lo[i]=0;
        tag_hi[i]=0;
    end
    // Register each RAM's output before the bank mux for Cyclone V.
    reg [31:0] data_low, data_high;
    reg [11:0] tag_low, tag_high;
    wire [31:0] value = address[2] ? data_high : data_low;
    wire [11:0] tag = address[2] ? tag_high : tag_low;
    reg pending, diagnostic;
    reg [3:0] parity;
    wire ctrl = address==32'h20084000 && size!=3;
    wire window = valid && address[31:17]==15'h0800 && !address[15] &&
                  address[1:0]==0 && size==2;
    wire ram = valid && enabled && address[31:25]==0;
    wire [11:0] index_word = address[14:3];
    wire [9:0] page = address[24:15];
    wire aligned = size==0 || (size==1 && !address[0]) || (size==2 && address[1:0]==0);
    // A crossing store touches the upper word of one line and the
    // lower word of the next. Each bank has one tag write port.
    wire cross_line = (size==2 && address[2] && |address[1:0]) ||
                      (size==1 && address[2:0]==7);
    wire lookup = ram && !write && aligned;
    // The primary cache consumes the entire quadword on a refill.
    // A crossing store can invalidate just one half of each line, so
    // checking the requested longword alone can resurrect stale bytes.
    wire hit = lookup && pending && tag_low[10:0]=={1'b1,page} &&
                                   tag_high[10:0]=={1'b1,page};
    assign read_line=hit ? {data_high,data_low} : ram_line;
    wire [3:0] byte_parity = {^value[31:24],^value[23:16],^value[15:8],^value[7:0]};
    wire [31:0] extracted = value >> {address[1:0],3'b0};
    assign waiting = ((window && !write) || lookup) && !pending;
    assign ready = ctrl || (window && (pending || write)) || hit;
    assign rdata = ctrl ? {size==2 ? parity : 4'b0,23'b0,enabled,2'b0,force_parity,diagnostic} :
                   hit ? extracted & (size==0 ? 32'hff : size==1 ? 32'hffff : 32'hffffffff) :
                   address[16] ? {byte_parity ^ 4'ha,8'd0,tag,8'd0} : value;
    wire tag_write = (window && write) || (lookup && pending && !hit) || (ram && write);
    wire [11:0] tag_data = window ? (address[16] ? wdata[19:8] : {1'b0,diagnostic,10'b0}) :
                           lookup ? {2'b01,page} : 12'd0;
    wire [11:0] lo_index = tag_write ? index_word+{11'd0,ram && write && cross_line} :
                            dma_index+{11'd0,dma_cross};
    wire [11:0] hi_index = tag_write ? index_word : dma_index;
    always @(posedge clk) begin
        if (waiting) begin
            data_low <= lo[index_word];
            data_high <= hi[index_word];
            tag_low <= tag_lo[index_word];
            tag_high <= tag_hi[index_word];
        end
        if (reset) begin
            pending <= 0;
            enabled <= 0;
            diagnostic <= 0;
            force_parity <= 0;
            parity <= 0;
        end else begin
            pending <= waiting;
            if (valid && ctrl && write) begin
                enabled <= wdata[4];
                diagnostic <= wdata[0];
                force_parity <= wdata[1];
            end
            if (pending && window && !address[16]) parity <= byte_parity;
        end
        // A disabled cache retains its contents during uncached RAM
        // writes. Firmware invalidates it through the data aperture.
        if (window && write && !address[16]) begin
            if (address[2]) hi[index_word] <= wdata;
            else lo[index_word] <= wdata;
        end else if (lookup && pending && !hit) begin
            lo[index_word] <= ram_line[31:0];
            hi[index_word] <= ram_line[63:32];
        end else if (ram && write && aligned && size==2) begin
            if (address[2]) hi[index_word] <= wdata;
            else lo[index_word] <= wdata;
        end
        // Diagnostics address the two longword tags independently.
        if (tag_write ? (!window || !address[2]) : dma_store)
            tag_lo[lo_index] <= tag_write ? tag_data : 12'd0;
        if (tag_write ? (!window || address[2]) : dma_store)
            tag_hi[hi_index] <= tag_write ? tag_data : 12'd0;
    end
endmodule
