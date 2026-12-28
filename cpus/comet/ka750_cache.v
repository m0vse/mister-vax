// EK-KA750-TD-002 section 2.5.5. Direct-mapped 4 KiB cache.
// One synchronous lookup port. The caller orders fills and invalidations
// and supplies complete longwords after CMI reads or write-throughs.
module ka750_cache(
    input wire clk, lookup, fill, invalidate, force_parity,
    input wire [23:0] address,
    input wire [31:0] data_in,
    output reg ready,
    output wire hit, tag_fault,
    output wire [3:0] data_fault,
    output wire [31:0] data_out
);
    wire [9:0] index = address[11:2];
    wire [11:0] tag = address[23:12];
    function [3:0] parity(input [31:0] data);
        parity = {~^data[31:24], ~^data[23:16], ~^data[15:8], ~^data[7:0]};
    endfunction
    reg [13:0] tags [0:1023];
    // XB can fetch before INIT reaches the first cache clear. Give
    // cold FPGA tags valid odd parity and no valid data. Warm resets
    // still rely on the microprogram's explicit invalidation sweep.
    integer i;
    initial for (i=0;i<1024;i=i+1) tags[i]=14'h1000;
    reg [35:0] lines [0:1023];
    reg [13:0] entry;
    reg [35:0] fetched;
    reg [11:0] requested;
    always @(posedge clk) begin
        ready <= lookup && !invalidate && !fill;
        if (invalidate) tags[index] <= {1'b0,1'b1,12'b0};
        else if (fill) begin
            // CMT098 MV.PARITY.TEST expects both checkers to fire
            // without changing the address comparison or the payload.
            tags[index] <= {1'b1,(~^tag) ^ force_parity,tag};
            lines[index] <= {parity(data_in) ^ {4{force_parity}},data_in};
        end
        if (lookup) begin
            requested <= tag;
            entry <= tags[index];
            fetched <= lines[index];
        end
    end
    assign hit = ready && entry[13] && requested == entry[11:0];
    assign tag_fault = ready && !(^entry[12:0]);
    assign data_out = fetched[31:0];
    assign data_fault = hit ? fetched[35:32] ^ parity(data_out) : 0;
endmodule
