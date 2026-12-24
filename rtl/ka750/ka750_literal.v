// CMT098 DEFIN.MIC LIT, RSRC, ROT, ALPCTL and MUX fields.
// MACRO.MIC LONLIT_[] complements the operand in the stored word.
module ka750_literal(
    input wire clk, reset, commit,
    input wire [79:0] word,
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

    // Claim WBUS only for implemented ALP paths. Other microorders
    // need the full ALU, scratchpad or another bus driver.
    always @* begin
        driven = 0;
        wbus = 0;
        if (format_code == 1 && word[57:48] == 10'h370 &&
            (rotate[5:3] == 3'b110 || rotate == 6'h38 ||
             rotate == 6'h3a || rotate == 6'h3c || rotate == 6'h3e)) begin
            driven = 1;
            wbus = rotated;
        end else if (format_code == 0 && rotate == 6'h16 &&
                     word[57:54] == 4'hf &&
                     (word[53:50] == 9 || word[53:50] == 13) &&
                     (source == 6'h35 || source == 6'h36)) begin
            // R.S with OR or XOR and a zero shifter operand.
            driven = 1;
            wbus = rbus;
        end
    end
endmodule
