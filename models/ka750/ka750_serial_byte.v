// Byte-level serial shift register. A byte accepted at edge n can
// leave at n+FRAME_CLOCKS. Hold a completed byte under backpressure.
module ka750_serial_byte #(parameter integer FRAME_CLOCKS=13020) (
    input wire clk, reset,
    input wire [7:0] in_data,
    input wire in_valid,
    output wire in_ready,
    output reg [7:0] out_data,
    output wire out_valid,
    input wire out_ready
);
    localparam WIDTH=$clog2(FRAME_CLOCKS+1);
    reg [WIDTH-1:0] remaining;
    assign out_valid = !reset && remaining==1;
    assign in_ready = !reset && (remaining==0 || (out_valid && out_ready));
    always @(posedge clk) begin
        if (reset) remaining <= 0;
        else if (in_ready && in_valid) begin
            remaining <= FRAME_CLOCKS[WIDTH-1:0];
            out_data <= in_data;
        end else if (remaining>1 || (out_valid && out_ready))
            remaining <= remaining-1'b1;
    end
endmodule
