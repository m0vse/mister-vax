// CMT098 DEFIN.MIC LIT, RSRC, ROT, ALPCTL and MUX fields.
// MACRO.MIC LONLIT_[] complements the operand in the stored word.
module ka750_literal(
    input wire clk, reset, commit,
    input wire [79:0] word,
    input wire [31:0] mbus, scratch_r, d,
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
    wire [31:0] rbus = source == 6'h35 ? long_literal :
                       source == 6'h36 ? 0 : scratch_r;

    always @(posedge clk) begin
        if (reset)
            long_literal <= 0;
        else if (commit && format_code == 3)
            long_literal <= ~word[62:31];
    end

    wire short_lit = format_code == 1 &&
        (rotate[5:3] == 3'b110 || rotate == 6'h38 ||
         rotate == 6'h3a || rotate == 6'h3c || rotate == 6'h3e);
    wire [63:0] mm = {mbus, mbus};
    wire [4:0] shift = {word[41:40] + 2'd1, 3'b0};
    reg [31:0] shifter;
    reg shift_valid;
    always @* begin
        shifter = 0;
        shift_valid = 1;
        if (short_lit) shifter = rotated;
        else if (format_code != 0) shift_valid = 0;
        else case (rotate)
            6'h08: shifter = {mbus[27:0],scratch_r[31:28]};
            6'h09: shifter = {mbus[3:0],scratch_r[31:4]};
            6'h0e: shifter = mm[{1'b0,shift} +: 32];
            6'h0f: shifter = {28'b0,mbus[3:0]};
            6'h16: shifter = 0;
            6'h1c: shifter = 32'd1 << word[41:40];
            6'h39: shifter = 32'hffffffff;
            default: shift_valid = 0;
        endcase
    end

    // DQ bits select the destination independently of the ALU result.
    always @* begin
        driven = 0;
        wbus = 0;
        if (format_code == 0 && word[57:50] == 8'h04 && source == 6'h36) begin
            driven = 1;
            wbus = mbus + {31'b0,word[59:58] == 2};
        end else if (format_code == 0 && word[57:50] == 8'h80 && source == 6'h36) begin
            driven = 1;
            wbus = d - {31'b0,word[59:58] == 2};
        end else if (format_code == 0 && word[57:50] == 8'h09) begin
            driven = 1;
            wbus = mbus | rbus;
        end else if (format_code == 0 && word[57:50] == 8'h54 &&
                     word[41:40] == 0 && !word[63]) begin
            driven = 1;
            wbus = {24'b0,mbus[7:0]} + rbus;
        end else if (shift_valid) begin
            case (word[57:50])
                8'hd7: begin driven = 1; wbus = shifter << 1; end
                8'hd4, 8'hdc: begin driven = 1; wbus = shifter; end
                8'hc4: begin driven = 1; wbus = d + shifter; end
                8'hc0: begin driven = 1; wbus = d - shifter; end
                8'h40: begin driven = 1; wbus = mbus - shifter; end
                8'h44: begin driven = 1; wbus = mbus + shifter; end
                8'h48: begin driven = 1; wbus = mbus & shifter; end
                8'h49: begin driven = 1; wbus = mbus | shifter; end
                8'h4d: begin driven = 1; wbus = mbus ^ shifter; end
                8'hf4: begin driven = 1; wbus = rbus + shifter; end
                8'hf9: begin driven = 1; wbus = rbus | shifter; end
                8'hfd: begin driven = 1; wbus = rbus ^ shifter; end
                default: ;
            endcase
        end
    end
endmodule
