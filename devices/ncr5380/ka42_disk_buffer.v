// KA42 shared disk buffer, four synchronous byte lanes. A CPU access
// can straddle two longwords. Address wrap applies to each lane.
module ka42_disk_buffer (
    input wire clk, reset, valid, write,
    input wire [31:0] address, wdata,
    input wire [1:0] size,
    output wire ready, waiting,
    output wire [31:0] rdata,
    input wire dma_valid,
    input wire [16:0] dma_offset,
    input wire [7:0] dma_data,
    output wire dma_ready,
    input wire dma_receive,
    output wire [7:0] dma_out
);
    reg large_buffer, pending;
    wire control = address == 32'h200c00e0 || address == 32'h200c01e0;
    wire small_window = address[31:15] == 17'h401a;
    wire big_window = address >= 32'h202d0000 && address < 32'h202f0000;
    wire access = valid && size != 3 && (small_window || big_window);
    wire [16:0] offset = small_window ? {2'b0,address[14:0]} : address[16:0]-17'h10000;
    reg dma_pending;
    wire available = !reset && !access && !(valid && control);
    assign dma_ready = dma_receive ? available : dma_pending;
    wire dma_fetch = available && dma_valid && !dma_receive && !dma_pending;
    wire from_disk = dma_valid && dma_ready && dma_receive;
    wire [16:0] location = (from_disk || dma_fetch) ? dma_offset : offset;
    wire [31:0] lanes;
    reg [1:0] read_offset;
    wire [31:0] rotated = 32'({lanes,lanes} >> {read_offset,3'b0});
    wire [31:0] mask = size==0 ? 32'hff : size==1 ? 32'hffff : 32'hffffffff;
    assign dma_out = rotated[7:0];
    assign waiting = access && !write && !pending;
    assign ready = (valid && control) || (access && (write || pending));
    assign rdata = control ? {31'b0,large_buffer} : rotated[31:0] & mask;
    always @(posedge clk) begin
        if (reset) begin
            pending <= 0;
            dma_pending <= 0;
            large_buffer <= 1;
        end else begin
            pending <= waiting;
            dma_pending <= dma_fetch;
            if (dma_fetch) read_offset <= dma_offset[1:0];
            if (waiting) read_offset <= offset[1:0];
            if (valid && control && write) large_buffer <= wdata[0];
        end
    end
    genvar n;
    generate for (n=0;n<4;n=n+1) begin : lane
        wire [7:0] data;
        wire [1:0] pos = 2'(n) - location[1:0];
        wire [14:0] word_addr = 15'((location + {15'b0,pos}) >> 2);
        wire [14:0] row = large_buffer ? word_addr : {3'b0,word_addr[11:0]};
        // Keep one synchronous write port per byte lane so Quartus
        // infers M10K RAM. CPU accesses exclude DMA via available.
        wire store = (from_disk && pos==0) || (access && write && mask[{pos,3'b0}]);
        wire [7:0] byte_in = from_disk ? dma_data : wdata[{pos,3'b0} +: 8];
        ka42_disk_lane ram(clk, row, waiting || dma_fetch, store, byte_in, data);
        assign lanes[n*8 +: 8] = data;
    end endgenerate
endmodule

// Quartus 17 expands a memory declared inside the generate loop
// into 262144 flip-flops per lane. Infer each lane independently.
/* verilator lint_off DECLFILENAME */
module ka42_disk_lane (
    input wire clk,
    input wire [14:0] row,
    input wire reading, writing,
    input wire [7:0] byte_in,
    output reg [7:0] data
);
    (* ramstyle = "M10K" *) reg [7:0] mem[0:32767];
    always @(posedge clk) begin
        if (writing) mem[row] <= byte_in;
        if (reading) data <= mem[row];
    end
endmodule
/* verilator lint_on DECLFILENAME */
