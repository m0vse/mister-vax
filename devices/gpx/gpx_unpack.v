// FCC four-bit runs. Hold the FIFO head until all four nibbles have
// been consumed, and allow the pixel sink to stall during long runs.
module gpx_unpack(
    input wire clk,reset,enable,valid,accept,
    input wire [15:0] data,
    output wire pop,pixel_valid,
    output wire [3:0] pixel
);
    reg [1:0] phase;
    reg [3:0] previous;
    reg seen,length_pending;
    reg [2:0] digits;
    reg [4:0] shift;
    reg [19:0] copies;
    wire [3:0] nibble=data[phase*4+:4];
    wire counting=length_pending || digits!=0;
    wire read_nibble=enable && valid && accept && (counting || copies==0);
    assign pop=read_nibble && phase==3;
    assign pixel_valid=enable && !counting && (copies!=0 || valid);
    assign pixel=copies!=0 ? previous : nibble;
    always @(posedge clk) begin
        if (reset || !enable) begin
            phase<=0; previous<=0; seen<=0; length_pending<=0;
            copies<=0; digits<=0; shift<=0;
        end else if (read_nibble) begin
            phase<=phase+1'b1;
            if (length_pending) begin
                length_pending<=0;
                if (nibble[3]) begin digits<=nibble[2:0]; shift<=0; end
                else copies<={17'd0,nibble[2:0]};
            end else if (digits!=0) begin
                copies<=copies | ({16'b0,nibble} << shift);
                shift<=shift+4;
                digits<=digits-1'b1;
            end else begin
                previous<=nibble;
                length_pending<=seen && previous==nibble;
                seen<=!seen || previous!=nibble;
            end
        end else if (accept && copies!=0) copies<=copies-1'b1;
    end
endmodule
