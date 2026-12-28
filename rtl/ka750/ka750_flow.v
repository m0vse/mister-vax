// D, VA, step counter and branch inputs used by INIT and MP.INVALIDATE.TB.
// CMT098 DEFIN.MIC, INIT.MIC pp.147-149 and MPRCHM.MIC MP.INVALIDATE.TB.
// A double-entry clear is serialized over the single TB write port.
// Hold the sequencer and all other registers until the second write.
module ka750_flow #(
    parameter [7:0] HW_REV = 8'hff
) (
    input wire clk, reset, execute, fpa_present,
    input wire [79:0] word,
    input wire [31:0] pc_after_stream, mbus, rbus, console_data, memscr, status_data, tu58_data,
    input wire [5:0] but_code,
    input wire [31:0] resolved_wbus,
    output reg [1:0] srk_status,
    output wire commit,
    output wire [31:0] wbus, long_literal,
    output wire driven,
    output reg [31:0] va, d, q,
    output reg [4:0] step_count,
    output reg flag1,
    output reg [13:0] branch_mask,
    output wire clear_cache, clear_tb,
    output wire [31:0] tb_address
);
    reg [4:0] position;
    reg [1:0] alus;
    // CMT098 pp.474–475. ALUS keeps the sized comparison across
    // formation of the address of the selected displacement.
    wire [4:0] top_bit = word[41:40]==0 ? 7 : word[41:40]==1 ? 15 : 31;
    wire reverse_sub = word[57:48]==10'h030;
    wire left_sign = reverse_sub ? rbus[top_bit] : mbus[top_bit];
    wire right_sign = reverse_sub ? mbus[top_bit] : rbus[top_bit];
    wire equal_result = word[41:40]==0 ? ~|wbus[7:0] :
                        word[41:40]==1 ? ~|wbus[15:0] : ~|wbus;
    reg [5:0] field_length;
    // PL_MSS captures the highest set bit for the PL*2 dispatch.
    function automatic [4:0] highest(input [31:0] bits);
        integer i;
        begin
            highest = 0;
            for (i=0;i<32;i=i+1)
                if (bits[i]) highest = i[4:0];
        end
    endfunction
    // TD tables 2-44 and 2-47. QSI is independent of ALU carry-in.
    wire serial_out, arithmetic_carry;
    wire alu_shift=word[51] && word[53:52]!=3;
    // TD pp.255-256, ROT orders that clock the position or size
    // latch cannot simultaneously select carry or shift input.
    wire rot_load = word[63:58]==6'h27 || word[63:58]==6'h2d ||
                    word[63:58]==6'h2f || word[63:58]==6'h3b ||
                    word[63:58]==6'h3d || word[63:58]==6'h3f;
    wire qsi=!rot_load && (word[62:60]==1 || word[62:60]==4 ||
             (word[62:60]==3 && (alu_shift ? serial_out : (word[48] ? q[0] : q[31]))) ||
             (word[62:60]==2 && (alu_shift ? word[48] && !word[50] && serial_out :
                                   wbus[31])) ||
             (word[62:60]==6 && wbus[30]) || (word[62:60]==7 && status_data[0]));
    // DC615 Chart 4. Ordinary Q shifts use the full register.
    // Multiply also drives the byte and word QSIO pins.
    wire [31:0] shifted_q = word[48] ? {qsi,q[31:1]} : {q[30:0],qsi};
    wire dr_shift = word[57:54] == 9;
    wire shift_q = dr_shift || word[57:54] == 3;
    reg flag0, flag2, flag3, noint, stack_flag;
    wire [5:0] op = word[30:25];
    reg second;
    assign clear_tb = execute && driven && op == 6'h29;
    assign tb_address = {va[31:10],second,va[8:0]};
    assign commit = execute && (!clear_tb || second);
    assign clear_cache = commit && driven && op == 6'h2d;

    // EK-KA750-TD-002 pp.267–270. Fold the setup shift and TOG
    // into Q[0]. Each MULFAST cycle after setup performs two B clocks.
    // D holds the upper product, ALKC the last bit shifted into Q.
    wire slow_mul = word[77:76]==0 && (word[57:48]==10'h27b || word[57:48]==10'h26b);
    reg mul_toggle;
    wire fast = word[77:76]==0 && (word[57:48]==10'h279 || word[57:48]==10'h269);
    // FLOAT.MIC pp.347–349. The low half is shifted into TEMP6.
    // Save both its carry/borrow and shifted-out bit for DIVDA/DIVDS.
    // ROT=0 shifts in zero. ROT=12 instead recirculates bit 31
    // in the literal datapath (XB walking bit, pp.1149–1150).
    wire div_low = word[77:76]==0 && word[63:58]==0 &&
                   (word[57:48]==10'h00c || word[57:48]==10'h01c);
    wire div_high = word[77:76]==0 && (word[57:48]==10'h26f || word[57:48]==10'h27f);
    // DC615 ALUSO (shift out) is distinct from the DC610 ALUS<0>
    // microbranch state. Either can be clocked without the other.
    reg alu_so, alkc;
    wire [32:0] half_result = {1'b0,div_high ? d : mbus} +
                              {1'b0,word[52] ? rbus : ~rbus} +
                              {32'b0,(div_high && alkc) ^ !word[52]};
    // EK-KA750-TD-002 pp.272–275, INTLOG.MIC pp.237–239.
    // Setup takes one subtract and shifts in the first dividend bit.
    // Each following pair of B clocks shifts two quotient bits into Q.
    // Keep the shifted-out sign separately for the next add/subtract.
    wire divfast = word[77:76]==0 && (word[57:48]==10'h26c || word[57:48]==10'h27c);
    // KA750 TD pp.272–274. Both divide orders perform one setup
    // iteration. SLOW continues with one iteration per M clock.
    wire divslow = word[77:76]==0 && (word[57:48]==10'h26e || word[57:48]==10'h27e);
    wire divide_order=divslow || divfast;
    reg arithmetic_loop;
    wire div_setup = !arithmetic_loop;
    reg div_negative;
    // INTLOG.MIC pp.233-239. PL=63/32 marks positive/negative
    // dividends. Overflow and divide by zero replace PL with 1/0.
    reg pl_high;
    wire carry_in = word[59:58]==1 ? alkc : word[59:58]==2 ||
                    (word[59:58]==3 && status_data[0]);
    // TD pp.254-255, 273. DIVSLOW setup uses D +/- R with ALUCI.
    wire [32:0] divisor = {word[52],rbus} + {32'b0,divslow && div_setup && !rot_load && carry_in};
    wire [32:0] rem1 = {!div_setup && div_negative,d} +
                       ((!div_setup && div_negative) ^ word[52] ? divisor : -divisor);
    wire [32:0] rem2 = {rem1[31:0],q[top_bit]} +
                       (rem1[32] ^ word[52] ? divisor : -divisor);
    wire [31:0] div_shift = div_setup || divslow ? {q[30:0],~rem1[32]} :
                                        {q[29:0],~rem1[32],~rem2[32]};
    // KA750 TD p.268. The first multiply cycle clears D and ALKC.
    // MULF preloads STEPC separately, before the first MULFAST.
    reg [1:0] mul_size;
    wire [31:0] magnitude = word[52] ? rbus : -rbus;
    wire [32:0] slow_partial = {1'b0,d} + (mul_toggle ? {1'b0,magnitude} : 0);
    wire [32:0] first = {1'b0,d} + (q[0] ? {1'b0,magnitude} : 0);
    wire [32:0] last = {1'b0,first[32:1]} + (q[1] ? {1'b0,magnitude} : 0);
    // TD Table 2-44. A constant serial input applies to setup
    // and to both multiply iterations (ECKAB 9352-9366).
    wire force_one = word[62:60]==1 || word[62:60]==4;
    wire [1:0] incoming = force_one ? 2'b11 : {last[0],first[0]};
    wire divide_serial = word[62:60]==1 || word[62:60]==5 ||
                         (word[62:60]==7 && status_data[0]) || q[top_bit];
    // IL.EMUL2 / IL.EMUL3, CMT098 p.226. ALKC transfers the
    // carry or borrow from the low half to the signed high half.
    wire add_alkc = word[77:76]==0 && word[63:58]==1 &&
                    (word[57:49]==9'h108 || word[57:48]==10'h230 || word[57:48]==10'h232);
    // FLOAT.MIC pp.306,309,329. R[ZERO] overrides the scratchpad
    // read for carry and borrow generation as well as for the sum.
    // RBUS source selection also feeds the ALK Q input (ECKAB 00C).
    wire [31:0] q_r = word[39:34]==6'h35 ? long_literal :
                      word[39:34]==6'h36 ? 0 : rbus;
    wire [31:0] alu_r = word[39:34]==6'h36 ? 0 : rbus;
    wire [31:0] high_result = word[53] ? alu_r - d - {31'b0,alkc} :
                                         alu_r + d + {31'b0,alkc};
    wire [31:0] alu_bus;
    wire alu_driven;
    wire [1:0] signed_sub_cc;
    wire read_aluf = word[77:76]==0 && word[57:48]==10'h37c;
    // CMT098 pp.878,884. REVLEVEL drives the revision straps on
    // WBUS while the literal shifter loads the processor type into D.
    // DECIMAL.MIC p.724 adds one packed unit above the sign nibble.
    wire decimal_literal = word[77:76]==1 && word[57:48]==10'h114;
    wire bcd_q=word[77:76]==0 && ((word[57:50]==8'h35 || word[57:50]==8'h31) && word[49:48]!=3);
    wire decimal_op = decimal_literal || bcd_q ||
                      (word[77:76]==0 && (word[57:50]==8'h01 || word[57:50]==8'h05));
    wire decimal_carry;
    wire [31:0] decimal_result;
    ka750_bcd decimal_alu(.a(mbus), .b(bcd_q ? q : decimal_literal ? {word[38:31],24'b0} :
        word[39:34]==6'h36 ? 32'b0 : rbus), .subtract(!word[52]),
        .carry_in(!decimal_literal && carry_in), .result(decimal_result), .carry_out(decimal_carry));
    wire read_flags = op==6'h1c && word[77:76]!=3;
    wire revision = op == 6'h11;
    assign driven = div_low || div_high || op == 6'h0c || decimal_op || read_flags || revision || read_aluf || add_alkc || op == 6'h1f || op == 4 || op == 6'h3a || op == 6'h1e || op == 6'h32 || alu_driven;
    // MS.COUNT.ONES reads STEPC onto WBUS, CMT098 p.515.
    // ECKAB 370-374. PHB reads CM.TP.FPD.FS.STEPC together.
    // FS is a separate stack flag, not a sixth counter bit.
    assign wbus = op == 6'h0c ? {status_data[31:30],2'b0,status_data[27],21'b0,
                                stack_flag,step_count} :
                  div_low ? {half_result[30:0],1'b0} :
                  div_high ? {half_result[30:0],!rot_load && alu_so} :
                  decimal_op ? decimal_result :
                  read_flags ? {status_data[31:30],2'b0,status_data[27],21'b0,
                                stack_flag,noint,flag3,flag2,flag1,flag0} :
                  revision ? {8'b0,HW_REV,16'b0} :
                  read_aluf ? {alu_so,alkc,30'b0} :
                  add_alkc ? high_result :
                  op == 4 ? status_data :
                  // DC630 drives ASTLVL on bits 26:24 (MPRCHM p.876).
                  op == 6'h3a ? status_data & 32'h07000000 :
                  op == 6'h1e ? console_data :
                  op == 6'h1f ? tu58_data :
                  op == 6'h32 ? memscr : alu_bus;


    wire [3:0] digit;
    // DC614, Tables 3 and 4 (pp.324-326). Keep the carry out of
    // PL+SL. Only the five position bits participate in the addition.
    wire crossing = ({2'b0,position}+{1'b0,field_length})>7'd32;
    wire [7:0] wb_byte = resolved_wbus[7:0];
    always @* begin
        casez (word[63:58])
            6'b000?11: srk_status={1'b0,pl_high};
            6'b000?0?,6'b000?10,6'b1001?0,6'h25: srk_status={field_length==0,crossing};
            6'b001???: srk_status=word[41:40];
            6'b01?0??: srk_status={digit!=0,digit!=11 && digit!=13};
            6'b01?1??: srk_status={wb_byte!=32 && wb_byte!=43 && wb_byte!=45,wb_byte!=45};
            6'h20: srk_status={field_length==0,1'b0};
            6'h21,6'h22: srk_status={field_length==0,pl_high};
            6'h23,6'h27: srk_status={|resolved_wbus[31:16],|resolved_wbus[15:0]};
            6'h28,6'h29,6'h2a: srk_status={position==0,pl_high};
            6'h2b: srk_status={position==0,1'b0};
            6'b1011??: srk_status={wb_byte>31,wb_byte==0 || wb_byte>32};
            default: srk_status={!wb_byte[7],wb_byte>=32 && wb_byte<=224};
        endcase
    end
    ka750_literal datapath(.sbus_digit(digit),.serial_out(serial_out),.arithmetic_carry(arithmetic_carry),.clk(clk), .reset(reset), .commit(commit),
        .word(word), .psl_c(status_data[0]), .alkc(alkc), .mbus(mbus), .scratch_r(rbus), .d(d), .q(q), .position(position), .pl_high(pl_high), .field_length(field_length), .long_literal(long_literal),
        .signed_sub_cc(signed_sub_cc), .wbus(alu_bus), .driven(alu_driven));

    // The branch sees the old flag and the decremented step count.
    always @* begin
        branch_mask = 0;
        case (but_code)
            // MPRCHM.MIC pp.878,883. FPA PRESENT? selects the odd
            // return when the optional FP750 is absent.
            6'h30: branch_mask[0] = !fpa_present;
            // The PHB pins see the same resolved bus as SRK.
            6'h0a: branch_mask[0] = resolved_wbus[0];
            6'h09: branch_mask[1:0] = resolved_wbus[1:0];
            6'h08: branch_mask[5:0] = resolved_wbus[5:0];
            6'h16: branch_mask[2:0] = {flag2,flag1,flag0};
            6'h15: branch_mask[1:0] = {flag1,flag2 ^ flag3};
            6'h14: branch_mask[1:0] = {flag1,flag0};
            6'h10: branch_mask[0] = flag0;
            6'h11: branch_mask[0] = noint;
            // DC629 FLAG4 qualifies MM.ALLOW.INT on CS address bit 1.
            6'h0b: branch_mask[1] = !noint;
            6'h13: branch_mask[0] = flag3;
            6'h0e: branch_mask[0] = |resolved_wbus[1:0];
            // DEFIN.MIC note 03. Branch on the old byte count.
            // No interrupt/timer request in the standalone engine.
            6'h0d: branch_mask[2:0] = step_count>=4 ? 3'd4 : step_count[2:0];
            // No writable control store installed (CMT098 pp.79,964).
            6'h27: branch_mask[0] = 1'b1;
            // DECIMAL.MIC BCDCHK tests both digits before correction.
            6'h26: branch_mask[0] = mbus[3:0]>9 || mbus[11:8]>9;
            // DEFIN.MIC FRO.FLTZ tests sign and extracted exponent.
            6'h2a: branch_mask[1:0] = {~mbus[15],|wbus};
            // FLOAT.MIC p.422. COUNT OR INT TIMER stops on underflow.
            6'h2c: if (word[70:69]==1) branch_mask[1] = wbus[top_bit];
            6'h0c: branch_mask[0] = step_count == 1;
            6'h12: branch_mask[2] = flag2;
            6'h17: branch_mask[1] = flag1;
            6'h1a: branch_mask[0] = stack_flag;
            6'h1b: branch_mask[1:0] = resolved_wbus[31:30];
            // CMT098 p.240. ASHL dispatches on the signed low byte.
            // CMT098 pp.443–445. The preceding signed ALU test
            // qualifies the position independently of a crossing field.
            // FLOAT.MIC p.305. The normalized exponent is a signed
            // word. Both zero and negative results enter FP.TESTPSL.
            6'h21: branch_mask[1:0] = word[57:48]==10'h2b0 || word[57:48]==10'h280 ?
                    signed_sub_cc : word[57:48]==10'h110 && word[63:58]==6'h2c ?
                    {wbus[15],~|wbus[15:0]} :
                    word[57:48]==10'h3a4 ? {alus[1],q[top_bit]} :
                    word[57:48]==10'h025 ?
                    {alus[1],wbus[31]} : alus;
            // MACRO.MIC M[].EQ.-1? ANDs the complemented source with -1.
            6'h36: if (word[57:48]==10'h13c && word[63:58]==6'h39)
                branch_mask[1] = ~|wbus;
            else if (word[57:48]==10'h39c)
                branch_mask[1:0] = equal_result ? 2 : 0;
            else branch_mask[1:0] = {alus[0],{1'b0,position}+field_length>32};
            6'h37: if (word[63:58]==6'h28 && word[57:48]==10'h047)
                branch_mask[1:0] = {position==0,pl_high};
            else if (word[63:58]==6'h39)
                branch_mask[1:0] = {~mbus[7], mbus[7] ? mbus[7:0]<8'he1 : mbus[7:0]>=32};
            else if (word[63:58]==6'h1f)
                branch_mask[1:0] = mbus[7:0]==8'h2d ? 0 :
                    (mbus[7:0]==8'h2b || mbus[7:0]==8'h20) ? 1 : 3;
            else if (word[63:58]==6'h1b)
                branch_mask[1] = |wbus[3:0];
            else if (word[63:58]==6'h18)
                // DEFIN.MIC SRKSTA during BCDSWP examines S<3:0>.
                branch_mask[1:0] = {|mbus[27:24],mbus[27:24]!=11 && mbus[27:24]!=13};
            else if (word[63:58]==6'h00)
                branch_mask[1:0] = srk_status; // PL+SL > 32 (CMODE.MIC 41315)
            else if (word[63:58]==6'h29)
                // SHIFT SIZE? distinguishes negative counts from positive
                // ones even when the low five bits are zero (CM.ASH).
                branch_mask[1:0] = srk_status;
            else if (word[63:58]==6'h3b && word[57:48]==10'h110)
                branch_mask[1] = !wbus[7];
            // KA750 Technical Description, Tables 2-56/57. All four
            // WBRANGE encodings inspect only the unsigned WBUS byte.
            else if (word[63:60]==4'hb)
                branch_mask[1:0] = {wbus[7:0]>31,wbus[7:0]==0 || wbus[7:0]>32};
            else if (word[24:20]==5'h11 || word[24:20]==5'h15)
                branch_mask[0] = {1'b0,position}+field_length>32;
            else branch_mask[1:0] = {|wbus[31:16],|wbus[15:0]};
            6'h2d: if (word[57:48]==10'h100 && (word[63:58]==6'h2c ||
                         (word[77:76]==1 && word[63:58]==6'h30)))
                branch_mask[1:0] = signed_sub_cc;
            // CMODE.MIC 41947–41954, 42107–42109. Select the multiply
            // or divide path from the saved and current operand signs.
            else if (word[32:25]==8'h46 && (word[57:48]==10'h3e4 || word[57:48]==10'h166))
                branch_mask[1:0] = {alus[1],wbus[top_bit]};
            else if (word[57:48]==10'h3d0 && word[70:69]==1) branch_mask[1] = wbus[top_bit];
            else if (word[57:48]==10'h141 && word[63]) branch_mask[0] = equal_result;
            else if (word[57:48]==10'h120 && word[39:31]==9'hf0) branch_mask[1:0] = alus;
            else if (word[57:48]==10'h3c7) branch_mask[0] = alus[0];
            // CMODE.MIC lines 41413 and 41958. SIGND samples the
            // shifted longword or D+ALKC, not the previous ALUS bits.
            else if ((word[63:58]==6'h29 && word[57:48]==10'h370 && word[32:31]==1) ||
                     ((word[57:48]==10'h39c || (word[63:58]==1 && word[57:48]==10'h210)) && word[41:40]==1))
                branch_mask[1:0] = {wbus[top_bit],equal_result};
            // DECIMAL.MIC p.634. Saving TEMP6 in TEMP13 leaves
            // DS.READ's BCD sign in ALUS for the source-sign branch.
            else if ((word[57:48]==10'h124 && word[70:69]==2) || word[57:48]==10'h370 ||
                     word[57:48]==10'h3e9)
                branch_mask[1:0] = alus;
            // DECIMAL.MIC pp.737,743 use the preceding BCD sign even
            // when an earlier digit already cleared the zero flag.
            else if (word[57:48]==10'h124 && word[32:31]==3)
                branch_mask[1:0] = alus;
            else if (word[57:48]==10'h124 && flag2) branch_mask[1:0] = {alus[1],wbus[31]};
            else if (divide_order || word[57:48]==10'h26a) branch_mask[1] = alus[1];
            else if (word[57:48]==10'h126 || word[57:48]==10'h280) branch_mask[1:0] = {wbus[31],~|wbus};
            else if ((word[57:48]==10'h3e4 && op==6'h25) || (word[57:48]==10'h129 && op==8))
                branch_mask[1:0] = alus;
            else if (word[57:48]==10'h3e4 && word[32:25]==8'h02)
                branch_mask[1:0] = {wbus[top_bit],equal_result};
            // FLOAT.MIC p.276 tests the signed longword in TEMP2
            // even when the destination operand is double precision.
            else if (word[57:48]==10'h010 && word[41])
                branch_mask[1:0] = {wbus[31] ^ ((mbus[31]==rbus[31]) && (mbus[31]!=wbus[31])),~|wbus};
            else if (word[57:48]==10'h3f0 && word[63:58]==6'h0d)
                branch_mask[1:0] = {wbus[31],~|wbus};
            // EDIT.MIC 34255 and 34351. SIGND CMP tests the current
            // digit (byte) or the signed source count (longword).
            else if (word[57:48]==10'h3c0 && word[63:58]==22 && word[68:64]==10)
                branch_mask[1:0] = {wbus[top_bit],equal_result};
            // MPRCHM.MIC p.867 checks the complemented high half of NICR.
            else if (word[57:48]==10'h3c0 && word[41:40]==1)
                // IANDE.MIC p.955. SPICR is biased by one.
                branch_mask[0] = equal_result;
            else if (word[57:48]==10'h360 && word[41:40]==1)
                branch_mask[0] = equal_result;
            else if (word[57:48]==10'h170)
                branch_mask[0] = equal_result;
            else if (word[57:48]==10'h124)
                branch_mask[1] = wbus[top_bit];
            // CONTRL.MIC p.468. Positive-step memory ACB compares
            // the limit in R against the updated index in M.
            else if (reverse_sub)
                branch_mask[1:0] = {left_sign!=right_sign ? left_sign : wbus[top_bit],equal_result};
            else if (word[57:48]==10'h380 || word[57:48]==10'h3b0)
                branch_mask[1:0] = signed_sub_cc;
            else if (word[57:48]==10'h157 || word[57:48]==10'h3e6)
                branch_mask[0] = alus[0];
            else if (word[32:25]==8'h86 || word[32:25]==8'hc2)
                branch_mask[1:0] = alus;
            else if (word[57:48]==10'h3a4 && op==2)
                branch_mask[1:0] = {wbus[top_bit],equal_result};
            else if (word[57:48]==10'h3a4)
                branch_mask[1:0] = {alus[1],wbus[top_bit]};
            else if (word[57:48]==10'h0a4)
                branch_mask[1] = wbus[top_bit];
            else if (word[63:58]==6'h29 && word[57:48]==10'h371)
                branch_mask[1:0] = {wbus[31],~|wbus};
            else if (word[77:76] == 0 && word[57:48] == 10'h12d && word[41:40] == 1)
                branch_mask[1:0] = {wbus[15],~|wbus[15:0]};
            else if ((word[77:76] == 1 && (word[57:50] == 8'hc0 || word[57:50] == 8'h40)) ||
                       (word[77:76] == 0 && (word[57:50] == 0 ||
                       (word[57:50] == 8'h50 && !word[63]) || word[57:50] == 8'h70)))
                branch_mask[1:0] = signed_sub_cc;
            // DEFIN.MIC INT-TIMSERV selects {!INT,TIMSERV}.
            // The standalone engine has no pending interrupt or timer inputs.
            6'h2b: branch_mask[1:0] = 2'b10;
            6'h25: branch_mask[0] = status_data[0];
            6'h29: branch_mask[0] = driven && wbus != 0;
            6'h28: branch_mask[0] = driven && wbus == 0;
            default: ;
        endcase
    end

    always @(posedge clk) begin
        if (reset) begin
            div_negative <= 0;
            pl_high <= 0;
            mul_toggle <= 0;
            arithmetic_loop <= 0;
            mul_size <= 0;
            alkc <= 0;
            second <= 0;
            va <= 0;
            d <= 0;
            q <= 0;
            position <= 0;
            alu_so <= 0;
            alus <= 0;
            field_length <= 0;
            flag0 <= 0;
            flag3 <= 0;
            noint <= 0;
            flag1 <= 0;
            flag2 <= 0;
            stack_flag <= 0;
            step_count <= 0;
        end else begin
            if (clear_tb) second <= !second;
            if (commit) begin
                if (driven && (op == 6'h25 || op == 6'h29 || op == 6'h2d))
                    va <= resolved_wbus;
                else if (driven && op == 6'h20)
                    va <= pc_after_stream + resolved_wbus;
                else if (op == 6'h22)
                    va <= va + 32'd4;
                // DC615 pp.43-46. Capture ASIO before shifting.
                if(word[77:76]==0 && word[51] && word[53:52]!=3 &&
                   !(word[57:54]==9 && word[53]))
                    alu_so <= serial_out;
                // EK-KA750-TD-002 Fig. 2-115, ALUS_DSDZ. The low
                // nibble encodes the sign and is excluded from the zero test.
                if (driven && word[77:76]==0 && word[32:25]==8'h06)
                    alus <= {wbus[3:0]==4'hb || wbus[3:0]==4'hd, ~|wbus[31:4]};
                // FLOAT.MIC pp.372–373. Compare the sign/exponent first,
                // then the unsigned trailing fraction when those tie.
                else if (word[77:76]==0 && (word[57:48]==10'h2b0 || word[57:48]==10'h280) &&
                         (word[32:25]==8'hc6 || word[32:25]==8'h86))
                    // Signed and unsigned ordering differ exactly when
                    // the two most significant bits disagree.
                    alus <= signed_sub_cc ^ {(!word[31] && (q[31] ^ d[31])),1'b0};
                // DECIMAL.MIC pp.769–772. Preserve the signed count
                // across the nibble/byte shifts until the ALUS branch.
                else if (word[32:25]==8'hc6 && (word[57:48]==10'h000 || word[57:48]==10'h100))
                    alus <= {wbus[31],~|wbus};
                else if (word[32:25]==8'hc6 && (word[57:48]==10'h118 || word[57:48]==10'h1e0 || word[57:48]==10'h3a4))
                    alus <= {wbus[31],equal_result};
                // DECIMAL.MIC p.774. The unrounded path uses
                // ALUS_UNSGN to indicate no overflow to DS.WRITE.
                else if (word[32:25]==8'h86 && word[57:48]==10'h340)
                    alus <= {1'b1,equal_result};
                else if (decimal_op && word[32:25]==8'h86)
                    // DECIMAL.MIC pp.659–660. Unsigned ALUS high reports
                    // no carry on addition and borrow on subtraction.
                    alus <= {decimal_carry ^ word[52],~|decimal_result};
                else if (word[32:25]==8'h86)
                    alus <= {left_sign!=right_sign ? right_sign : wbus[top_bit],equal_result};
                // SRK latch inputs are on the resolved WBUS, including
                // an external RDM driver with ALP output disabled (TD p.288).
                if (word[77:76]==0 && word[63:58]==6'h2f)
                    {pl_high,position} <= resolved_wbus[5:0];
                if (word[77:76]==0 && word[63:58]==6'h27)
                    {pl_high,position} <= {1'b0,highest(mbus)};
                if (word[77:76]==0 && word[63:58]==6'h2d)
                    field_length <= resolved_wbus[5:0];
                if (word[77:76]==0 && word[63:58]==6'h3f)
                    position[4:3] <= resolved_wbus[1:0];
                if (word[77:76] == 1 && word[63:58] == 6'h3d)
                    field_length <= word[36:31];
                // OLIT0.PL_LIT loads position even when ALP output is disabled.
                if (word[77:76] == 1 && word[63:58] == 6'h3b) begin
                    position <= word[35:31];
                    pl_high <= word[36];
                end
                // FP.CVTLF, CMT098 p.276. Rounding the normalized fraction
                // can carry into the exponent on the following microcycle.
                if (word[77:76]==1 && word[57:48]==10'h110)
                    alkc <= wbus < mbus;
                else if (decimal_op)
                    alkc <= decimal_carry;
                // CS.M3 compares addresses. WB_ALUF returns the borrow on WBUS<30>.
                else if (word[77:76]==1 && word[57:48]==10'h081)
                    alkc <= mbus < q;
                // FLOAT.MIC p.284 doubles the discarded fraction.
                // The following MDR addition consumes the carry as the round bit.
                else if (word[77:76]==0 && word[57:48]==10'h010)
                    alkc <= mbus[31]==alu_r[31] ? mbus[31] : !wbus[31];
                else if (word[77:76]==0 && word[57:48]==0)
                    alkc <= mbus < rbus;
                // FP.ADDDRTN negates the low half using zero minus M.
                // A nonzero low half borrows from the upper subtraction.
                else if (word[77:76]==0 && word[57:48]==10'h130 && word[63:58]==6'h16)
                    alkc <= |wbus;
                else if (word[77:76]==0 && word[57:48]==10'h030)
                    alkc <= alu_r < mbus;
                // FLOAT.MIC pp.341–342. The cross products accumulate
                // through M+Q and D+R+ALKC before the final high word.
                else if (word[77:76]==0 && word[57:48]==10'h090)
                    alkc <= mbus[31]==q[31] ? q[31] : !wbus[31];
                else if (add_alkc && !word[53])
                    alkc <= d[31]==alu_r[31] ? d[31] : !wbus[31];
                else if (word[77:76]==0 && (op==6'h2e || op==6'h22) && word[57:48]==10'h080)
                    alkc <= mbus < q;
                else if(word[77:76]==0 && (!word[53] || word[53:50]==12) &&
                        word[53:50]!=1 && word[53:50]!=5 && word[57:54]!=9 &&
                        !(word[57:54]==13 && word[53]))
                    alkc <= arithmetic_carry;
                if (!read_aluf) arithmetic_loop <= fast || slow_mul || divide_order;
                if (div_low) begin
                    alkc <= half_result[32] ^ !word[52];
                    alu_so <= half_result[31];
                end else if (div_high) begin
                    d <= wbus;
                    // TD p.276, ECKAB lines 9623-9632. The carry pin
                    // enters Q, the saved low-half ASIO bit enters D.
                    q <= {q[30:0],half_result[32]};
                    alus <= {half_result[31],1'b0};
                end else if (divide_order) begin
                    if (div_setup || divslow) begin
                        alus[1] <= rem1[32];
                        alu_so <= rem1[31];
                    end
                    else if (but_code==2) alus[1] <= rem2[32];
                    div_negative <= div_setup || divslow ? rem1[31] : rem2[31];
                    d <= but_code==2 ? rem2[31:0] :
                         div_setup || divslow ? {rem1[30:0],divide_serial} :
                                     {rem2[30:0],q[top_bit-1'b1]};
                    q <= divfast && !div_setup ? div_shift : top_bit==7 ? {24'b0,div_shift[7:0]} :
                         top_bit==15 ? {16'b0,div_shift[15:0]} : div_shift;
                end else if (word[77:76]==0 && word[57:56]!=3 &&
                             word[55:53]==3'b010 && word[51:48]==4'h7) begin
                    // ECKAB 009. Write the resolved R source (including
                    // LONLIT) to D while Q samples M, extended M or old D.
                    if(word[52]) d<=wbus;
                    case(word[57:56])
                        1: q<=word[41:40]==0 ? {{24{mbus[7]}},mbus[7:0]} :
                              word[41:40]==1 ? {{16{mbus[15]}},mbus[15:0]} : mbus;
                        2: q<=d;
                        default: q<=mbus;
                    endcase
                end else if (word[77:76]==0 && word[57:48]==10'h27a) begin
                    d <= d & ~rbus;
                    q <= {q[30:0],qsi};
                end else if (slow_mul) begin
                    // TD pp.267-269. Setup clocks Q0 into TOG, then
                    // one partial-product bit is generated per clock.
                    mul_toggle <= q[0];
                    if (!arithmetic_loop) begin
                        d <= 0;
                        q <= (q >> 1) |
                            (qsi ? (32'd1 << top_bit) : 0);
                        alkc <= 0;
                        alu_so <= 0;
                        mul_size <= word[41:40];
                    end else begin
                        d <= slow_partial[32:1];
                        q <= force_one ? (q >> 1) | (32'd1 << top_bit) :
                             word[41:40]==0 ? {24'b0,slow_partial[0],q[7:1]} :
                             word[41:40]==1 ? {16'b0,slow_partial[0],q[15:1]} :
                                           {slow_partial[0],q[31:1]};
                        alkc <= slow_partial[0];
                    end
                end else if (fast && !arithmetic_loop) begin
                    d <= 0;
                    if (force_one) q <= (q >> 1) | (32'd1 << top_bit);
                    mul_size <= word[75:73]==3'b101 ? word[72:71] : word[41:40];
                    alkc <= 0;
                end else if (fast) begin
                    d <= last[32:1];
                    alkc <= last[0];
                    q <= mul_size==0 ? {24'b0,incoming,q[7:2]} :
                         mul_size==1 ? {16'b0,incoming,q[15:2]} : {incoming,q[31:2]};
                end else if (driven && word[77:76] != 3) begin
                    // TD Tables 2-46/47. DQ2 always shifts Q, even if
                    // the destination field suppresses the D write.
                    if(word[77:76]==0 && (word[57:54]==1 || word[57:54]==3 ||
                       word[57:54]==11 || (word[57:54]==9 && word[53:50]<10) ||
                       word[57:48]==10'h268 || word[57:48]==10'h26d) && word[57:48]!=10'h05c &&
                       // Both OR orders preserve Q across boot reads and
                       // page probes for an unaligned write.
                       word[57:48]!=10'h0e4 && word[57:48]!=10'h0f4 && word[57:48]!=10'h0d7 && word[57:48]!=10'h0c7 &&
                       word[57:48]!=10'h2c7 && word[57:48]!=10'h2d7) begin
                        q<=shifted_q;
                        if(word[49] || dr_shift) d<=wbus;
                    end else if(word[77:76]<=1 && (word[57:48]==10'h347 || word[57:48]==10'h357)) begin
                        q<=d;
                        if(word[52]) d<=wbus;
                    end else
                    // FLOAT.MIC p.373. Load the rotated index and saved
                    // limit fractions together before unsigned comparison.
                    if (word[77:76]==0 && word[57:48]==10'h3d7) begin
                        d <= wbus;
                        q <= q_r;
                    end
                    // EDIV reads the low dividend from TEMP1 while
                    // zeroing TEMP0. On exceptions recover it and clear D.
                    else if (word[77:76]==0 && word[57:48]==10'h05c)
                        q <= {q[30:0],mbus[31]};
                    else if (word[77:76]==0 && word[57:48]==10'h0d7) begin
                        d <= q;
                        q <= mbus;
                    end
                    else if (word[77:76]==0 && word[57:48]==10'h3c7)
                        q <= q_r;
                    // CMT098 p.513, Q_SEXT.M with an independent
                    // literal on WBUS for the step counter.
                    else if (word[77:76] == 0 && word[57:48] == 10'h1c7 && word[41:40]==2)
                        q <= mbus; // DECIMAL.MIC p.798, Q_PCBACK alongside R0.RR.24
                    else if (word[77:76] == 1 && word[57:48] == 10'h1c7)
                        q <= word[41:40] == 0 ? {{24{mbus[7]}},mbus[7:0]} :
                             word[41:40] == 1 ? {{16{mbus[15]}},mbus[15:0]} : mbus;
                    else if (word[57:48] == 10'h047 || word[57:48] == 10'h0c7)
                        q <= mbus;
                    // DEFIN.MIC WX_D_Q.Q_D exchanges the old values.
                    else if (word[57:48] == 10'h2d7) begin
                        d <= q;
                        q <= d;
                    end else if (word[57:48] == 10'h2c7)
                        q <= d;
                    else begin
                        if (word[49] || dr_shift) d <= revision ? alu_bus : wbus;
                        if (shift_q && !word[48] &&
                            (word[62:60] == 4 || word[62:60] == 1))
                            q <= {q[30:0],1'b1};
                        else if (shift_q && !word[48] && word[62:60] == 3)
                            q <= {q[30:0],q[31]};
                        else if (!shift_q && word[48]) q <= wbus;
                    end

                end
                // EK-GA750-RM-001 scan p.261, status flag inputs.
                // Both IRD1 decodes clear all six microprogram flags.
                if (but_code == 4 || but_code == 5)
                    {stack_flag,noint,flag3,flag2,flag1,flag0} <= 6'b0;
                else if (op==6'h18 && driven && word[77:76]!=3)
                    {stack_flag,noint,flag3,flag2,flag1,flag0} <= resolved_wbus[5:0];
                else case (word[75:71])
                    5'h00: flag0 <= 0;
                    5'h08: flag0 <= 1;
                    5'h03: flag3 <= 0;
                    5'h0b: flag3 <= 1;
                    5'h04: noint <= 0;
                    5'h0c: noint <= 1;
                    5'h01: flag1 <= 0;
                    5'h09: flag1 <= 1;
                    5'h05: stack_flag <= 0;
                    5'h0d: stack_flag <= 1;
                    5'h02: flag2 <= 0;
                    5'h0a: flag2 <= 1;
                    default: ;
                endcase
                // EK-GA750-RM-001 PHB 2.1.2 (scan p.262). IRD1 and
                // IRD1TST clear STEPC even if the previous path left it set.
                if (but_code == 4 || but_code == 5)
                    step_count <= 0;
                else if (driven && op == 8)
                    step_count <= resolved_wbus[4:0];
                else if (but_code == 6'h0d)
                    step_count <= step_count - 5'd4;
                else if (but_code == 6'h0c || word[75:71] == 5'h13)
                    step_count <= step_count - 1'b1;
                else if (word[75:73] == 3'b101)
                    step_count <= (5'd4 << word[72:71]) - 5'd2;
            end
        end
    end
endmodule
