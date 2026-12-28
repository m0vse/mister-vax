// First register of the monochrome cursor chip. No sprite pipeline yet.
module ka42_cursor (
    input wire clk, reset, valid, write,
    input wire [31:0] address,
    input wire [15:0] data,
    input wire [1:0] size,
    output wire ready,
    output reg [15:0] command
);
    assign ready = write && address == 32'h200f0000 && size == 1;
    always @(posedge clk) begin
        if (reset) command <= 0;
        else if (valid && ready) command <= data;
    end
endmodule
