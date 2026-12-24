// CMT098 DEFIN.MIC LIT, RSRC, ROT, ALPCTL and MUX fields.
// MACRO.MIC LONLIT_[] complements the operand in the stored word.
module ka750_literal(
    input wire clk, reset, commit,
    input wire [79:0] word,
    input wire [31:0] va, d,
    output reg [31:0] long_literal,
    output reg [31:0] wbus,
    output reg driven
);
    wire [1:0] format_code = word[77:76];
    wire [5:0] rotate = word[63:58];
    wire [5:0] source = word[39:34];
    wire [8:0] immediate = word[39:31];
    wire [31:0] extended = {{23{rotate[3]}}, immediate};
    wire [63:0] duplicated = {extended, extended};
    wire [5:0] right_shift = {1'b0, rotate[2:0], 2'b00};
    wire [31:0] rotated = duplicated[right_shift +: 32];
    wire [31:0] rbus = source == 6'h35 ? long_literal : 32'b0;

    always @(posedge clk) begin
        if (reset)
            long_literal <= 0;
        else if (commit && format_code == 3)
            long_literal <= ~word[62:31];
    end

    wire short_lit = format_code == 1 &&
        (rotate[5:3] == 3'b110 || rotate == 6'h38 ||
         rotate == 6'h3a || rotate == 6'h3c || rotate == 6'h3e);
    wire minus_one = format_code == 0 && rotate == 6'h39;
    wire [31:0] shifter = short_lit ? rotated : (minus_one ? 32'hffffffff : 0);

    // DQ bits select the destination independently of the ALU result.
    always @* begin
        driven = 0;
        wbus = 0;
        if (short_lit || minus_one || (format_code == 0 && rotate == 6'h16)) begin
            case (word[57:50])
                8'hdc: begin driven = 1; wbus = shifter; end
                8'hc4: begin driven = 1; wbus = d + shifter; end
                8'hc0: begin driven = 1; wbus = d - shifter; end
                8'h44: if (word[68:64] == 5'h1b) begin
                    driven = 1;
                    wbus = va + shifter;
                end
                8'hf9, 8'hfd: if (format_code == 0 && !minus_one &&
                    (source == 6'h35 || source == 6'h36)) begin
                    driven = 1;
                    wbus = rbus;
                end
                default: ;
            endcase
        end
    end
endmodule
