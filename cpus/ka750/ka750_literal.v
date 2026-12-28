// CMT098 DEFIN.MIC LIT, RSRC, ROT, ALPCTL and MUX fields.
// MACRO.MIC LONLIT_[] complements the operand in the stored word.
module ka750_literal(
    input wire clk, reset, commit, psl_c, alkc,
    input wire [79:0] word,
    input wire [31:0] mbus, scratch_r, d, q,
    input wire [4:0] position,
    input wire pl_high,
    input wire [5:0] field_length,
    output reg [31:0] long_literal,
    output reg [31:0] wbus,
    output wire [1:0] signed_sub_cc,
    output wire serial_out, arithmetic_carry,
    output wire [3:0] sbus_digit,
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
    wire [63:0] rr = {rbus,rbus};
    // VF.VSUB.MEM3, CMT098 p.443. For a crossing field TEMP2
    // supplies the lower part while MDR holds the following longword.
    wire [63:0] mr_pair = {mbus,rbus};
    wire [63:0] field_pair = {mbus,scratch_r};
    wire [63:0] mm = {mbus, mbus};
    wire [4:0] shift = {word[41:40] + 2'd1, 3'b0};
    // DEFIN.MIC RR.MR.S, RR.MR.PS and RL.RM.PS. Rotate the
    // concatenated pair to splice the field into one or two longwords.
    wire [4:0] field_end = position + field_length[4:0];
    wire [5:0] end_index = 6'd32 - {1'b0,field_end};
    wire [5:0] left_index = 6'd32 - {1'b0,position};
    wire [31:0] extract_mask = ~(32'hffffffff << field_length);
    reg [31:0] shifter;
    assign sbus_digit=shifter[3:0];
    reg shift_valid;
    always @* begin
        shifter = 0;
        shift_valid = 1;
        // Table 2-55 MINUS1 ignores the literal field in either format.
        if (format_code<=1 && rotate==6'h39) shifter=32'hffffffff;
        else if (format_code == 1 && rotate == 6'h2b)
            shifter = {23'b0,immediate} << position;
        else if (format_code==1 && (rotate==6'h3b || rotate==6'h3d || rotate==6'h3f)) shifter = {23'h7fffff,immediate};
        else if (short_lit) shifter = rotated;
        else if (format_code==1 && rotate==6'h1c) shifter=32'd1 << word[41:40];
        else if (format_code != 0) shift_valid = 0;
        else case (rotate)
            6'h00: shifter = field_pair[{1'b0,position} +: 32] & extract_mask;
            6'h01: shifter = mm[{1'b0,position} +: 32] & extract_mask;
            6'h02: shifter = rr[{1'b0,position} +: 32] & extract_mask;
            6'h06: shifter = rr[{1'b0,position} +: 32];
            6'h03: shifter = $signed(mbus) >>> position; // ASR.M.P
            // FLOAT.MIC p.277 shifts the leading one out of the fraction.
            6'h04: shifter = mr_pair[{1'b0,position} +: 32];
            // EK-KA750-TD-002 fig.2-97. GETFPF restores the hidden one.
            6'h19: shifter = {2'b01,mbus[6:0],mbus[31:16],rbus[31:25]};
            // EK-KA750-TD-002 fig.2-98. Fraction high bits sit below
            // the exponent in the first VAX word. Sign is ORed from D.
            6'h1a: shifter = {mbus[24:9],1'b0,rbus[7:0],mbus[31:25]};
            6'h05: shifter = mm[{1'b0,position} +: 32];
            6'h07: shifter = field_pair[{1'b0,field_length[4:0]} +: 32];
            6'h08: shifter = {mbus[27:0],rbus[31:28]};
            6'h09: shifter = {mbus[3:0],scratch_r[31:4]};
            // DEFIN.MIC XZ.PTX, XZ.VPN and RL.MM.PTE.
            6'h0c: shifter = {9'b0,mbus[29:7]};
            6'h0d: shifter = {11'b0,mbus[29:9]};
            6'h11: shifter = {mbus[22:0],mbus[31:23]};
            // FLOAT.MIC p.277. Shift the low fraction into the second longword.
            6'h0b: shifter = mr_pair[9 +: 32];
            6'h0a: shifter = rr[{1'b0,shift} +: 32];
            6'h0e: shifter = mm[{1'b0,shift} +: 32];
            6'h0f: shifter = {28'b0,mbus[3:0]};
            // DEFIN.MIC GETEXP and FPLIT for F- and D-floating operands.
            6'h10: shifter = {24'b0,mbus[14:7]};
            // TD Fig. 2-99 and ECKAB 7709-7714. SRM passes all
            // eight lanes, including the two high bits of a raw operand.
            6'h1e: shifter = {16'b0,4'b0100,mbus[7:0],4'b0};
            6'h12: shifter = {mbus[31:16],16'b0};
            6'h14: shifter = {mbus[31:24],24'b0};
            6'h13: shifter = {mbus[31:8],8'b0};
            // EK-KA750-TD-002 Fig. 2-101. BCDSWP reverses the
            // four bytes while preserving digit order within each byte.
            // EK-KA750-TD-002 Fig. 2-102, CVTPN. The R bus supplies
            // the zone nibbles and M supplies two packed source bytes.
            6'h1b: shifter = {rbus[19:16],mbus[11:8],rbus[3:0],mbus[15:12],
                               rbus[7:4],mbus[3:0],rbus[3:0],mbus[7:4]};
            // EK-KA750-TD-002 Fig. 2-103, CVTNP in memory order.
            6'h1f: shifter = {rbus[19:16],rbus[27:24],rbus[3:0],rbus[11:8],
                               mbus[19:16],mbus[27:24],mbus[3:0],mbus[11:8]};
            6'h18: shifter = {mbus[7:0],mbus[15:8],mbus[23:16],mbus[31:24]};
            6'h15: shifter = rbus << 7; // FP.ADDDOP1.30, p.322
            6'h16: shifter = 0;
            6'h17: shifter = rbus << word[41:40]; // ASL.SIZ
            6'h1c: shifter = 32'd1 << word[41:40];
            6'h1d: shifter = $signed(mbus) >>> 3;
            6'h20: shifter = field_pair[end_index +: 32];
            6'h2e,6'h2f: shifter = {26'b0,field_length};
            // DEFIN.MIC RL.RR.P. INSV undoes the speculative register
            // rotation before raising a reserved operand fault (p.449).
            6'h22: shifter = rr[left_index +: 32];
            6'h23: shifter = field_pair[{1'b0,left_index[4:0]} +: 32];
            // VFIELD.MIC pp.443–445. Rotate the field sign bit
            // into bit 31 before the arithmetic shift by -size.
            6'h26: shifter = rr[{1'b0,field_end} +: 32];
            6'h25: shifter = mm[{1'b0,field_end} +: 32];
            6'h24: shifter = field_pair[{1'b0,field_end} +: 32];
            6'h21: shifter = mm[left_index +: 32];
            // ASR.M.-P uses the low five bits of minus PL.
            6'h2a: shifter = $signed(mbus) >>> left_index[4:0];
            // TD p.298. Minus PL selects the rotator. For ASL
            // its mask suppresses every lane at a zero count.
            6'h28: shifter = position==0 ? 0 : rbus << position;
            6'h29: shifter = position==0 ? 0 : mbus << position;
            // PUSH/POP doubles PL via ALPCTL. SISR compares and
            // copies the original position (MPRCHM.MIC pp.865-866).
            6'h2c,6'h2d: shifter = word[57:48]==10'h3dc ? {25'b0,pl_high,position,1'b0} : {26'b0,pl_high,position};

            default: shift_valid = 0;
        endcase
    end

    // CMT098 p.214, ADWC. ROTSRK/PSLC selects the old carry on
    // both the write and the following flag-setting cycle.
    // FLOAT.MIC pp.309,329. ROTSRK/ALKC also chains R-M borrow.
    wire plus_one = (rotate==1 && (word[57:48]==10'h010 || word[57:48]==10'h030) && alkc) ||
                    word[59:58] == 2 || (rotate == 3 && psl_c);
    wire [31:0] carry_in = {31'b0,plus_one};
    // CMT098 p.59 CCBR SIGND. Comparing the operands also accounts for
    // signed overflow in D-S and M-R comparisons.
    wire mr_sub = format_code == 0 && word[57:50] == 0;
    wire xm_sub = format_code == 0 && word[57:50] == 8'h50 && !word[63];
    wire ms_sub = word[57:50] == 8'h40 || word[57:50] == 8'h70;
    wire qr_sub = format_code==0 && word[57:49]==9'h1d8;
    wire rq_sub = format_code==0 && word[57:48]==10'h380;
    // FLOAT.MIC p.368. The sign of the increment selects the
    // subtraction order, with the operands swapped on p.369 if both
    // floating-point values are negative.
    wire qd_sub = format_code==0 && word[57:48]==10'h2b0;
    wire dq_sub = format_code==0 && word[57:48]==10'h280;
    wire [31:0] lhs = qd_sub || qr_sub ? q : rq_sub ? rbus : mr_sub || xm_sub || ms_sub ? mbus : d;
    wire [31:0] rhs = qd_sub ? d : dq_sub ? q : qr_sub ? rbus : rq_sub ? q : mr_sub || xm_sub ? rbus : shifter;
    assign signed_sub_cc = word[41:40] == 0 ?
        { $signed(lhs[7:0]) < $signed(rhs[7:0]), lhs[7:0] == rhs[7:0] } :
        word[41:40] == 1 ?
        { $signed(lhs[15:0]) < $signed(rhs[15:0]), lhs[15:0] == rhs[15:0] } :
        { $signed(lhs) < $signed(rhs), lhs == rhs };
    wire [31:0] xm = word[41:40] == 0 ? {24'b0,mbus[7:0]} :
                     word[41:40] == 1 ? {16'b0,mbus[15:0]} : mbus;
    wire [31:0] sx = word[41:40] == 0 ? {{24{mbus[7]}},mbus[7:0]} :
                     word[41:40] == 1 ? {{16{mbus[15]}},mbus[15:0]} : mbus;
    wire [31:0] mr_sum = mbus + rbus + carry_in;
    wire [31:0] dr_sum = d + rbus + carry_in;
    wire [31:0] rq_sum = rbus + q + carry_in;
    wire [31:0] mq_sum = mbus + q + carry_in;
    // TD tables 2-42 to 2-45. The M/R result is selected before
    // the D/Q load enables. ALUSHF 0/1 shift in a constant.
    wire [31:0] mr_diff=mbus-rbus-carry_in;
    wire [31:0] mr_logic=mbus & rbus;
    wire [31:0] mr_pre=word[53] ? mr_logic : word[52] ? mr_sum : mr_diff;
    wire [31:0] d_logic=d & (word[55] ? q : rbus);
    wire alu_in=word[62:60]==1 || word[62:60]==5 ||
                // TD Table 2-44, right shift copies WBUS<30>.
                (word[62:60]==6 && !word[50] && d_logic[31]) ||
                (word[62:60]==7 && psl_c) ||
                (word[62:60]==3 && (word[50] ? d_logic[31] : d_logic[0]));
    // MP01024 DPM10, TD Tables 2-41 to 2-45. Select both ALP
    // operands before computing shift-out and the carry/borrow pin.
    wire [3:0] mux=word[57:54], fn=word[53:50];
    wire use_s=mux==4 || mux==7 || mux==12 || mux==13 || mux==15;
    wire [31:0] a=mux>=14 ? rbus : mux==13 ? 0 : mux>=8 ? d :
                  mux>=5 ? (word[63] ? sx : xm) : mbus;
    wire [31:0] b=use_s ? shifter : mux[1] ? q : rbus;
    wire fixed_inputs=use_s || rotate==6'h27 || rotate==6'h2d ||
                      rotate==6'h2f || rotate==6'h3b || rotate==6'h3d || rotate==6'h3f;
    wire ci=!fixed_inputs && (rotate[1:0]==1 ? alkc :
             rotate[1:0]==2 || (rotate[1:0]==3 && psl_c));
    wire sub=!fn[2] || fn==12;
    wire [31:0] lhs_pin=fn==12 ? b : a;
    wire [31:0] rhs_pin=fn==12 ? a : b;
    wire [32:0] sum_pin={1'b0,lhs_pin}+{1'b0,rhs_pin^{32{sub}}}+{32'b0,sub^ci};
    assign arithmetic_carry=sum_pin[32]^sub;
    wire [31:0] before_shift=fn[3] ? a & b : sum_pin[31:0];
    assign serial_out=fn[0] ? before_shift[31] : before_shift[0];
    wire q_shift=mux==1 || mux==3 || mux==9 || mux==11;
    wire serial_in=!fixed_inputs && (word[62:60]==1 || word[62:60]==5 ||
        (word[62:60]==7 && psl_c) ||
        (word[62:60]==6 && !fn[0] && before_shift[31]) ||
        (word[62:60]==3 && !q_shift && serial_out) ||
        (word[62:60]==3 && q_shift && (word[48] ? q[0] : q[31])) ||
        (word[62:60]==2 && q_shift && fn[0] && (word[48] ? q[0] : q[31])));
    wire [31:0] shifted=fn[0] ? {before_shift[30:0],serial_in} :
                                    {serial_in,before_shift[31:1]};
    // DQ bits select the destination independently of the ALU result.
    always @* begin
        driven = 0;
        wbus = 0;
        // DEFIN.MIC ALPCTL WX_R.Q_M and WX_Q.Q_M.
        // VF.FFS isolates the least set bit with (-field) AND field.
        // TD tables 2-41, 2-42, 2-52. DQ2 may shift Q independently
        // while the arithmetic result is routed to D.
        if(format_code==0 && word[57:56]==2 && word[53:51]==5 &&
           !(word[54] && !word[55])) begin
            driven=1; wbus=word[50] ? {d_logic[30:0],alu_in} : {alu_in,d_logic[31:1]};
        end else if (format_code==0 && word[57:54]==0 && word[62:61]==0 &&
            word[51:50]>=2 && word[53:52]!=3) begin
            driven=1;
            wbus=word[50] ? {mr_pre[30:0],word[60]} : {word[60],mr_pre[31:1]};
        end else if (format_code==0 && word[57:54]==0 && word[49:48]==1) begin
            driven=1;
            case(word[53:50])
                0: wbus=mr_diff;
                4: wbus=mr_sum;
                8: wbus=mr_logic;
                9: wbus=mbus | rbus;
                12: wbus=rbus-mbus-carry_in;
                13: wbus=mbus ^ rbus;
                14: wbus=mbus & ~rbus;
                15: wbus=~mbus & rbus;
                default: driven=0; // Decimal adjust is selected in ka750_flow.
            endcase
        end else if (format_code==0 && word[57:50]==8'h10) begin
            driven=1; wbus=mbus-rbus-carry_in;
        end else if (format_code==0 && word[57:49]==9'h160) begin
            driven=1; wbus=d-q-carry_in;
        end else if (format_code==0 && word[57:49]==9'h168) begin
            driven=1; wbus=d+q+carry_in;
        end else if (format_code<=1 && word[57:56]==3 &&
                     word[55:53]==3'b010 && word[51:48]==7) begin
            driven=shift_valid; wbus=shifter;
        end else if (format_code==0 && word[57:48]==10'h05c) begin
            // FLOAT.MIC p.282, (MB Q).RL.1
            driven = 1; wbus = {mbus[30:0],q[31]};
        end else if (format_code==0 && ((word[57:48]==10'h129 && rotate==6'h39) || (word[57:48]==10'h11a && rotate==6'h16))) begin
            // DECIMAL.MIC p.629, STEPC_Q_M[TEMP8].SR.1 and D_M[TEMP8].SR.1
            driven = 1; wbus = mbus >> 1;
        end else if (format_code==0 && word[57:48]==10'h0d7) begin
            driven = 1; wbus = q;
        end else if (format_code==0 && word[57:48]==10'h371 && rotate==6'h39) begin
            driven = 1; wbus = 32'hffffffff;
        end else if (format_code==1 && rotate==6'h3b && (word[57:48]==10'h120 || word[57:48]==10'h364) && word[39:31]==511) begin
            driven = 1; wbus = mbus;
        end else if (format_code==0 && word[57:48]==10'h364 && word[68:64]==22) begin
            driven = 1; wbus = mbus;
        end else if (format_code==0 && word[57:48]==10'h3c7) begin
            driven = 1; wbus = 0;
        end else if (format_code==0 && word[57:48]==10'h381) begin
            driven = 1; wbus = -q;
        end else if (format_code==0 && word[57:48]==10'h26a) begin
            driven = 1; wbus = d;
        end else if (format_code==0 && word[57:48]==10'h230) begin
            // VF.VSUB.REG5 (p.445) loads PL with zero minus D.
            driven = 1; wbus = rbus - d - carry_in;
        end else if (format_code==0 && word[57:48]==10'h330) begin
            driven = 1; wbus = -d;
        end else if (format_code == 0 && word[57:48] == 10'h3f0 && rotate==6'h0d) begin
            driven = 1; wbus = shifter - rbus;
        end else if (format_code == 0 && word[57:48] == 10'h3f0 && rotate==6'h16) begin
            driven = 1; wbus = -rbus;
        end else if (format_code == 0 && word[57:48] == 10'h1e0 && rotate==6'h39) begin
            driven = 1; wbus = sx;
        end else if (format_code == 0 && word[57:50] == 8'h4c && (rotate==6'h16 || rotate==6'h17)) begin
            // CHAR.MIC p.568 uses zero. DECIMAL.MIC p.694 doubles
            // the quotient byte count before subtracting the digit count.
            driven = 1; wbus = shifter - mbus;
        end else if (short_lit && word[57:50] == 8'h4c) begin
            driven = 1; wbus = shifter - mbus;
        end else if (qd_sub || dq_sub) begin
            driven = 1; wbus = lhs - rhs;
        end else if (rq_sub || qr_sub) begin
            driven = 1; wbus = lhs - rhs - carry_in;
        end else if (format_code == 0 && (word[57:48] == 10'h200 || (word[57:48] == 10'h202 && source != 6'h36))) begin
            driven = 1; wbus = d - rbus;
        end else if (format_code == 0 && (word[57:48] == 10'h210 || word[57:48] == 10'h212)) begin
            driven = 1; wbus = dr_sum;
        end else if (format_code == 0 && word[57:48] == 10'h171) begin
            driven = 1; wbus = rbus - sx;
        end else if (format_code == 0 && word[57:48] == 10'h3b8) begin
            driven = 1; wbus = rbus & ~q;
        end else if (format_code == 0 && word[57:48] == 10'h39c) begin
            driven = 1; wbus = rq_sum << 1;
        // ECKAB listing 1499-1513. Q source and D load are independent
        // of the R path selected by WX_R and WX_D_R.
        end else if (format_code==0 && word[57:56]!=3 &&
                     word[55:53]==3'b010 && word[51:48]==4'h7) begin
            driven = 1; wbus = rbus;
        end else if ((format_code == 0 && word[57:48] == 10'h0c7) ||
                     (format_code <= 1 && (word[57:48] == 10'h2c7 || word[57:48] == 10'h2d7))) begin
            driven = 1; wbus = q;
        end else if (format_code == 0 && word[57:48] == 10'h13c) begin
            // INTLOG.MIC p.210 selects all ones on the shifter for MCOM.
            driven = shift_valid; wbus = ~mbus & shifter;
        end else if (format_code == 0 && word[57:48] == 10'h158) begin
            driven = 1; wbus = {17'b0,mbus[15:1]};
        end else if (format_code == 0 && word[57:48] == 10'h3dc && rotate==6'h16) begin
            // DECIMAL.MIC 27813. SL.1 with the zero shifter input.
            driven = 1; wbus = rbus << 1;
        end else if (format_code == 0 && word[57:48] == 10'h3d8) begin
            driven = shift_valid; wbus = (shifter + rbus) >> 1;
        end else if (format_code == 0 && word[57:48] == 10'h018) begin
            // EDIT.MIC p.846 halves the original source length.
            driven = 1; wbus = mr_sum >> 1;
        end else if (format_code == 0 && word[57:48] == 10'h318) begin
            driven = shift_valid; wbus = (d + shifter) >> 1;
        end else if (format_code <= 1 && word[57:48] == 10'h118) begin
            driven = 1; wbus = (mbus + shifter) >> 1;
        end else if (format_code == 0 && word[57:48] == 10'h332) begin
            // CHAR.MIC p.585. The second source has residual bytes.
            driven = 1; wbus = -d;
        end else if (format_code == 0 && word[57:48] == 10'h160) begin
            // CHAR.MIC p.592. Mask the zero-extended table byte.
            driven = 1; wbus = xm & rbus;
        end else if (format_code == 0 && word[57:48] == 10'h170) begin
            driven = 1; wbus = rbus - xm;
        end else if (format_code == 0 && (word[57:49] == 9'h01a || word[57:48] == 10'h0b4)) begin
            // INTLOG.MIC p.219, XOR2 and XOR3.
            driven = 1; wbus = mbus ^ (word[55] ? q : rbus);
        end else if (format_code == 0 && word[57:48] == 10'h1b4) begin
            // INTLOG.MIC p.209. Compare the sign-extended result with Q.
            driven = 1; wbus = sx ^ q;
        end else if (format_code == 0 && (word[57:48] == 10'h030 || word[57:48] == 10'h032)) begin
            driven = 1; wbus = rbus - mbus - carry_in;
        end else if (format_code == 0 && word[57:48] == 10'h3bc) begin
            driven = 1; wbus = ~rbus & q;
        end else if (format_code == 0 && word[57:48] == 10'h026) begin
            driven = 1; wbus = mbus | rbus;
        end else if (format_code == 0 && word[57:48] == 10'h01a) begin
            driven = 1; wbus = mr_sum >> 1;
        end else if (format_code == 0 && word[57:50] == 8'h08) begin
            driven = 1; wbus = mbus & rbus;
        end else if (format_code == 0 && word[57:48] == 10'h190) begin
            driven = 1; wbus = xm + q;
        end else if (format_code == 0 && word[57:48] == 10'h0a0) begin
            driven = 1; wbus = mbus & q;
        end else if (format_code == 0 && word[57:48] == 10'h03c) begin
            driven = 1; wbus = ~mbus & rbus;
        end else if (format_code == 0 && word[57:48] == 10'h038) begin
            driven = 1; wbus = mbus & ~rbus;
        end else if (format_code == 0 && word[57:48] == 10'h0b8) begin
            driven = 1; wbus = mbus & ~q;
        end else if (format_code == 0 && word[57:48] == 10'h0a4) begin
            driven = 1; wbus = mbus | q;
        end else if (format_code <= 1 && word[57:49] == 9'h040) begin
            driven = 1; wbus = mbus - q - carry_in;
        end else if (format_code == 0 && word[57:50] == 8'h04 &&
                     (source != 6'h36 || word[49:48]==0)) begin
            driven = 1; wbus = mr_sum;
        end else if (format_code == 0 && word[57:48] == 10'h1dc) begin
            driven = 1; wbus = xm << 1;
        end else if (format_code == 0 && word[57:48] == 10'h12d) begin
            driven = 1; wbus = mbus << 1;
        end else if (mr_sub) begin
            driven = 1; wbus = mbus - rbus - carry_in;
        end else if (format_code == 0 && word[57:50] == 8'h07 && word[62:60] == 3) begin
            driven = 1; wbus = {mr_sum[30:0],mr_sum[31]};
        end else if (format_code==0 && word[57:48]==10'h141 && word[63]) begin
            driven = 1; wbus = sx - rbus;
        end else if (xm_sub) begin
            driven = 1; wbus = xm - rbus - carry_in;
        end else if (format_code == 0 && word[57:50] == 8'h59 && word[63]) begin
            driven = 1;
            wbus = sx | rbus;
        end else if (format_code == 0 && word[57:50] == 8'h54 && word[63]) begin
            driven = 1; wbus = sx + rbus + carry_in;
        end else if (format_code == 0 && word[57:50] == 8'h59 && !word[63]) begin
            driven = 1; wbus = xm | rbus;
        end else if (format_code == 0 && word[57:50] == 8'h5d && !word[63]) begin
            driven = 1; wbus = xm ^ rbus;
        end else if (format_code == 0 && word[57:54] == 4'h2) begin
            case (word[53:50])
                4: begin driven = 1; wbus = mq_sum; end
                7: begin driven = 1; wbus = (mq_sum << 1) | {31'b0,word[60]}; end
                12: begin driven = 1; wbus = q - mbus - carry_in; end
                13: begin driven = 1; wbus = mbus ^ q; end
                default: ;
            endcase
        end else if (format_code == 0 && word[57:48] == 10'h0e4) begin
            driven = 1; wbus = xm | q;
        end else if (format_code == 0 && word[57:50] == 8'h0d) begin
            driven = 1; wbus = mbus ^ rbus;
        end else if (format_code == 0 && word[57:50] == 8'hed) begin
            driven = 1; wbus = rbus ^ q;
        end else if (format_code == 0 && word[57:50] == 8'he8) begin
            driven = 1; wbus = rbus & q;
        end else if (format_code == 0 && word[57:50] == 8'he9) begin
            driven = 1; wbus = rbus | q;
        end else if (format_code == 0 && word[57:50] == 8'h3d) begin
            driven = 1; wbus = mbus ^ q;
        end else if (format_code == 0 && word[57:50] == 8'ha4) begin
            driven = 1; wbus = d + q + carry_in;
        end else if (format_code == 0 && word[57:50] == 8'had) begin
            driven = 1; wbus = d ^ q;
        end else if (format_code == 0 && word[57:50] == 8'h89) begin
            driven = 1; wbus = d | rbus;
        end else if (format_code == 0 && word[57:50] == 8'h8d) begin
            driven = 1; wbus = d ^ rbus;
        end else if (format_code == 0 && word[57:48] == 10'h02c && rotate == 6'h0c) begin
            // MP.MFPR.PMR, CMT098 line 36148. (M AND R).RL.1
            driven = 1; wbus = {mbus[30:0] & rbus[30:0],mbus[31] & rbus[31]};
        end else if (format_code == 0 && word[57:49] == 9'h1cc && rotate == 6'h0c) begin
            // BO.WRITE_WALK0, CMT098 line 5587. Rotate the sum right one bit.
            driven = 1; wbus = {rq_sum[0],rq_sum[31:1]};
        end else if (format_code == 0 && word[57:50] == 8'he7) begin
            driven = 1; wbus = (rq_sum << 1) | {31'b0,word[60]};
        end else if (format_code == 0 && word[57:50] == 8'he4) begin
            driven = 1; wbus = rq_sum;
        end else if (format_code == 0 && word[57:50] == 8'h97) begin
            driven = 1; wbus = dr_sum << 1;
        end else if (format_code == 0 && word[57:50] == 8'h37) begin
            driven = 1; wbus = mq_sum << 1;
        end else if (format_code == 0 && word[57:50] == 8'hf8 && source == 6'h36) begin
            driven = 1; wbus = 0;
        end else if (format_code == 0 && word[57:50] == 8'h04 && source == 6'h36) begin
            driven = 1;
            wbus = mbus + {31'b0,word[59:58] == 2};
        end else if (format_code == 0 && word[57:50] == 8'h80 && source == 6'h36) begin
            driven = 1;
            wbus = d - {31'b0,word[59:58] == 2};
        end else if (format_code == 0 && word[57:50] == 8'h09) begin
            driven = 1;
            wbus = mbus | rbus;
        end else if (format_code == 0 && word[57:50] == 8'h54 && !word[63]) begin
            // IANDE.MIC p.938 uses ZEXT(MDR)+R[TEMP7] with word size.
            driven = 1; wbus = xm + rbus + carry_in;
        end else if (shift_valid) begin
            case (word[57:50])
                // CONSOL.MIC p.172 compares the zero-extended XB word
                // with the device name rotated down from TEMP1.
                8'h70: begin driven = 1; wbus = (word[63] ? sx : xm) - shifter; end
                8'h71: begin driven = 1; wbus = shifter; end
                8'hff: begin driven = 1; wbus = ~rbus & shifter; end
                8'h7e: begin driven = 1; wbus = (word[63] ? sx : xm) & ~shifter; end
                8'hf6: begin driven = 1; wbus = (rbus + shifter) >> 1; end
                8'h79: begin driven = 1; wbus = (word[63] ? sx : xm) | shifter; end
                8'h7d: begin driven = 1; wbus = (word[63] ? sx : xm) ^ shifter; end
                8'hd7: begin driven = 1; wbus = shifter << 1; end
                // BCDCHK passes the M-bus pair to the low result byte.
                8'hf5: begin driven = 1; wbus = shifter; end
                8'hd9, 8'hf7, 8'hd4, 8'hdc: begin driven = 1; wbus = shifter; end
                8'hd8: begin driven = 1; wbus = ~shifter; end
                8'hc8: begin driven = 1; wbus = d & shifter; end
                8'hce: begin driven = 1; wbus = d & ~shifter; end
                8'hcd: begin driven = 1; wbus = d ^ shifter; end
                8'hc9: begin driven = 1; wbus = d | shifter; end
                8'hc7: begin driven = 1; wbus = (d + shifter) << 1; end
                8'hc4: begin driven = 1; wbus = d + shifter; end
                // FLOAT.MIC p.300. Test 31 minus the exponent gap.
                8'hcc: begin driven = 1; wbus = shifter - d; end
                8'hc0: begin driven = 1; wbus = d - shifter; end
                8'h40: begin driven = 1; wbus = mbus - shifter; end
                8'h44: begin driven = 1; wbus = mbus + shifter; end
                8'h4e: begin driven = 1; wbus = mbus & ~shifter; end
                // DECIMAL.MIC p.676. Double the isolated leading digit.
                8'h4b: begin driven = 1; wbus = (mbus & shifter) << 1; end
                8'h48: begin driven = 1; wbus = mbus & shifter; end
                8'h49: begin driven = 1; wbus = mbus | shifter; end
                8'h4d: begin driven = 1; wbus = mbus ^ shifter; end
                // FLOAT.MIC p.400 R[GPR.R]-0. ROT/ZERO is a full
                // shifter selection, not the two-bit ROTSRK carry field.
                8'hf0: begin driven = 1; wbus = rotate==6'h16 ? rbus : rbus - shifter - carry_in; end
                8'hf4: begin driven = 1; wbus = rbus + shifter; end
                // FLOAT.MIC p.312. R[TEMP2] AND zero also clears FLAGS.
                // DECIMAL.MIC p.655. Shift the masked destination length into Q and STEPC.
                8'hfa: begin driven = shift_valid; wbus = (rbus & shifter) >> 1; end
                8'hf8: begin driven = 1; wbus = rbus & shifter; end
                8'hf9: begin driven = 1; wbus = rbus | shifter; end
                8'hfd: begin driven = 1; wbus = rbus ^ shifter; end
                default: ;
            endcase
        end
        // ALP W mux, ECKAB 8549. DQ3 selects the shifted
        // D register on WX independently of the arithmetic shift-out.
        if (format_code==0 && mux==9 && fn<8 && word[49] && fn[1]) begin
            driven=1;
            wbus=fn[0] ? {d[30:0],serial_in} : {serial_in,d[31:1]};
        end
        // Remaining ordinary ALU orders. MUX 9 also encodes the
        // ALUOD multiply/divide sequencer and has its own result path.
        if (!driven && format_code==0 && (!use_s || shift_valid) &&
            !(mux==9 && fn>=8 && word[57:48]!=10'h268 && word[57:48]!=10'h26d) && !(mux==13 && fn>=8)) begin
            case(fn)
                0,4,12: begin wbus=sum_pin[31:0]; driven=1; end
                2,3,6,7,10,11: begin wbus=shifted; driven=1; end
                default: ;
            endcase
        end
    end
endmodule
