// KA420 secondary-cache diagnostic data and tag windows. Normal memory
// transactions bypass the cache until the fill and eviction path exists.
module ka42_cache (
    input wire clk, reset, valid, write,
    input wire [31:0] address, wdata,
    input wire [1:0] size,
    output wire ready, waiting,
    output wire [31:0] rdata
);
    reg [31:0] words[0:16383];
    reg [31:0] value;
    reg pending, enabled;
    reg [3:0] parity;
    wire ctrl = address==32'h20084000 && size!=3;
    wire window = valid && address[31:17]==15'h0800 && !address[15] &&
                  address[1:0]==0 && size==2;
    wire [13:0] index_word = {address[16],address[14:2]};
    assign waiting = window && !write && !pending;
    assign ready = ctrl || (window && (pending || write));
    assign rdata = ctrl ? {size==2 ? parity : 4'b0,23'b0,enabled,4'b0} : value;
    always @(posedge clk) begin
        if (window && write) words[index_word] <= wdata;
        if (waiting) value <= words[index_word];
        if (reset) begin
            pending <= 0;
            enabled <= 0;
            parity <= 0;
        end else begin
            pending <= waiting;
            if (valid && ctrl && write) enabled <= wdata[4];
            if (pending && !address[16])
                parity <= {^value[31:24],^value[23:16],^value[15:8],^value[7:0]};
        end
    end
endmodule
