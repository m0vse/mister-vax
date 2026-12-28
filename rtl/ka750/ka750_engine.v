// Microinstruction latch, sequencer, selected DPM operations and status.
// External address cycles fetch without retiring the previous instruction.
// Memory maintenance outputs use the pre-commit VA.
`ifndef KA750_IMAGE
`define KA750_IMAGE ""
`endif
module ka750_engine #(parameter IMAGE = `KA750_IMAGE, parameter integer BIT_CLOCKS=434, parameter WITH_PCS=0, parameter WITH_MAINT=0, parameter WITH_CMI_PEER=0, parameter WITH_ECC=0,
    parameter integer CLOCKS_PER_US=50, parameter WITH_FP_MULF=0, parameter WITH_FP_MULD=WITH_FP_MULF,
    parameter WITH_FP_ADD=0, parameter WITH_FP_DIV=0, parameter WITH_FP_CVT=0) (
`ifdef KA750_RDM
    output wire [3:0] probe_vector,
    output wire probe_irq_l,probe_timer_l,probe_trap,probe_init_l,probe_dinh_l,probe_gen_dest_l,probe_force_tb_l,probe_force_cache_l,probe_mbus15_l,probe_xb,probe_cm,probe_dst_rmode,probe_ld_osr_l,probe_ird1,probe_fetch,probe_service,probe_halt,
    output wire [1:0] probe_dsize,probe_isize_l,
    input wire ccs_scan,
    input wire [13:0] scan_address,
    output wire [79:0] scan_word,
    output wire scan_error,
    input wire dcs_execute,
    input wire [79:0] diagnostic_word,
    output wire [13:0] cpu_next,
    output wire dcs_advance,
`endif
    input wire clk, reset, advance, external_enable, fp_absent,
    input wire [13:0] external_address,
    input wire wd_drive,
    input wire [31:0] wd,
    input wire patch_redirect,
    input wire [79:0] patch_slices,
    output wire [12:0] patch_lookup,
    input wire [1:0] panel_action, boot_device,
    input wire rx_valid,
    input wire [7:0] rx_data,
    output wire rx_take, tx, tx_ready,
    input wire rdm_vector,
    input wire [31:0] rdm_data,
    input wire [1:0] br_level,
    input wire [9:0] br5_vector,
    output wire br5_grant,
    input wire [31:0] memscr, tu58_data,
    output wire tu58_read, memscr_write,
    output wire memory_request, memory_write, unsupported,
    input wire toy_seed,
    input wire [31:0] toy_base,
    input wire peer_lock_request, peer_unlock,
    output wire peer_lock_granted,
    output wire memory_read_lock, memory_write_unlock,
    output wire [31:0] memory_address, memory_write_data,
    input wire memory_ready, memory_fault, memory_nxm, memory_corrected,
    output wire [3:0] memory_lanes,
    output reg pme,
    output wire force_parity, caer_write,
    input wire [3:0] caer,
    input wire [31:0] memory_read_data,
    input wire panel_halt, panel_locked, aclo,
    output reg [3:0] memscar,
    output reg cache_disabled, cache_write_only,
    output wire [2:0] ird_count,
    output wire [31:0] pc,
    output wire prefetch,
    output wire [7:0] ir, osr,
    output wire [31:0] scbb, fpd_offset,
    output wire [13:0] address,
    output wire [79:0] word,
    output wire [3:0] depth,
    output wire present, parity_error, commit, driven, dispatching,
    output wire [31:0] wbus, va, d, long_literal,
    output wire [4:0] step_count, ipl, software_level,
    output wire [2:0] ast_level,
    output wire interrupt_stack, flag1,
    output wire processor_init, io_init, console_write, tu58_write,
    output reg [1:0] crar, trar,
    output wire clear_tb, clear_cache,
    output wire [31:0] tb_address
);
    wire [13:0] branch_mask, flow_mask;
    wire pte_branch, probe;
    wire [5:0] but_code;
    wire [4:0] ms = word[68:64];
    wire [31:0] stream, rbus, mbus;
    wire available;
    reg mme, replace_group;
    // MPRCHM 862 writes PME from rotated Q. Reading PMR uses the PCB.

    always @(posedge clk)
        if (reset || processor_init) pme <= 0;
        else if (commit && driven && word[30:25]==6'h14) pme <= wbus[31];
    // CMT098 p.479, 0774 combines WRITE and IRD1. The old
    // instruction must complete its store before a missing opcode
    // can vector to MM.MIC. Use the plain IRD1 at 0722 (p.457)
    // for the second cycle, leaving PC and the operand latches alone.
    // IANDE.MIC p.969, REI restores SP from M[TEMP9] during
    // IRD1. A miss on the resumed opcode must see the new stack.
    wire restore_sp = !word[76] && word[70:69]==2 && word[39:34]==6'h1e;
    // INTLOG.MIC p.210, 00EE has WRITE.NOTREG and IRD1 together.
    // Both the register and memory form must retire before an XB
    // fault can save the following PC as the restart address.
    // INTLOG.MIC p.208 combines CCOP1/CCOP2 with IRD1. Finish
    // the previous condition-code or register update before taking
    // an XB fault. FLOAT.MIC p.384 clears R2 with SPW at 06FE
    // even though WCTRL and CC match the plain 0722 fetch.
    wire defer_fetch = mme && but_code == 4 && !available &&
                       (((word[32:25]!=8'h02 || word[70:69]!=0) && word[24:20]==7) ||
                        word[24:20] == 5'h18 || word[24:20] == 5'h1a || restore_sp);
    wire decode_cycle = but_code == 4 || but_code == 5;
    wire decode = decode_cycle && !defer_fetch;
    // CMT098 pp.253, 506–507 and 1091. Native IRD1 takes two
    // bytes even for HALT and NOP. Their microroutines adjust PC.
    // IRDx with a MOVL register destination consumes one specifier.
    // INC/DEC CNT0 inhibits OSR load (CMT098 pp.250–251).
    reg [3:0] nzvc;
    // PSL_WB and PSW_WB load DV, FU, IV and T. CC_WB leaves them alone.
    reg [3:0] psw_controls;
    // DC610 section 2.5. CCBR can exercise the branch PLA even
    // outside the native conditional opcode range. The 10 select
    // is inferred from ECKAB 099/09A, including both N and Z set.
    reg compatibility_mode,trace_pending;
    reg console_halt,console_cold;
    always @(posedge clk) begin
        if(reset) console_cold<=0;
        else if(console_write && crar==3) console_cold<=wbus[23];
        if(reset || io_init) console_halt<=0;
        else if(console_write && crar==3)
            console_halt<=wbus[20] || (console_halt && !wbus[22]);
    end
    wire conditional, branch_taken;
    wire branch_nv=nzvc[3]^nzvc[1];
    // ECKAB 09A lines 2837-2849. CM selects the V input as
    // well, separating NZ=11 with V clear from NZ=11 with V set.
    wire branch_pin=ir==8'h10 ? ((nzvc[3]^nzvc[2]) || (compatibility_mode && nzvc[1])) :
        compatibility_mode && ir==8'h11 ? 1'b1 :
        compatibility_mode && ir[7:2]==6'h05 ?
            ((branch_nv || (ir[1] && nzvc[2]))==ir[0]) : branch_taken;
    ka750_branch branch_decode(.opcode(stream[7:0]), .nzvc(nzvc), .conditional(conditional), .taken());
    ka750_branch branch_test(.opcode(ir), .nzvc(nzvc), .conditional(), .taken(branch_taken));
    wire order_complete;
    reg return_inhibit, rsbc_inhibit;
    wire bus_inhibit = return_inhibit || rsbc_inhibit;
    wire native = but_code == 4;
    assign dispatching = order_complete && native;
    wire irdx = but_code == 1 && ird_count < 2;
    wire unsupported_memory;
    wire [3:0] mode_offset;
    // INTLOG.MIC tables on scan pp.245 and 255. ADDL3/SUBL3 use
    // OS.RED twice. The second source moves the first from MDR to Q.
    // ADD/SUB byte, word and longword. A memory modify operand
    // reaches the same MDR +/- Q final operation as a third operand.
    // CMT098 pp.220–221 and 247. BIS2/BIC2 uses the same modify cycle as ADD2.
    function automatic is_bit_modify(input [7:0] opcode);
        is_bit_modify = opcode[7] && opcode[6:5]!=3 && (opcode[4:2]==3'b010 || opcode[4:1]==6);
    endfunction
    wire bit_modify = is_bit_modify(ir);
    function automatic multiply_op(input [7:0] opcode);
        multiply_op = opcode[7] && opcode[6:5]!=3 && opcode[4:1]==2;
    endfunction
    wire multiply = multiply_op(ir);
    function automatic divide_opcode(input [7:0] opcode);
        divide_opcode = opcode[7] && opcode[6:5]!=3 && opcode[4:1]==3;
    endfunction
    wire divide = divide_opcode(ir);
    function automatic integer_math(input [7:0] opcode);
        integer_math = divide_opcode(opcode) || multiply_op(opcode) || is_bit_modify(opcode) || (opcode[7] && opcode[6:5]!=3 && opcode[4:2]==0) || opcode[7:1]==7'h6c;
    endfunction
    function automatic is_compare(input [7:0] opcode);
        is_compare = opcode[7] && opcode[6:5]!=3 &&
                     (opcode[4:0]==5'h11 || opcode[4:0]==5'h13);
    endfunction
    wire compare = is_compare(ir);
    wire low_branch = ir[7:1]==7'h74;
    wire arithmetic = integer_math(ir);
    // INTLOG pp.214,218. Both carry operations modify operand two.
    wire sbwc = ir==8'hd9;
    wire three_operand = arithmetic && ir[0] && !sbwc;
    wire modify = arithmetic && !three_operand && ird_count==0 && mode_offset!=0;
    wire memory_result = arithmetic && !three_operand && ird_count==1 && osr[7:4]!=5;
    wire rotl = ir == 8'h9c;
    function automatic is_mova(input [7:0] opcode);
        is_mova = opcode==8'h7e || opcode==8'h9e || opcode==8'h3e || opcode==8'hde;
    endfunction
    wire ashl = ir == 8'h78;
    function automatic case_opcode(input [7:0] opcode);
        case_opcode = opcode[7] && opcode[6:5]!=3 && opcode[4:0]==15;
    endfunction
    reg fpd;
    wire crc = ir==8'h0b;
    // DECIMAL.MIC p.628. MOVP and CMPP3 share the operand fetch.
    wire movp_or_cmpp3 = ir[7:1]==7'h1a;
    wire editpc = ir==8'h38;
    wire divp = ir==8'h27;
    wire ashp = ir==8'hf8;
    wire cvtlp = ir==8'hf9;
    wire cvtpl = ir==8'h36;
    wire cmpp4 = ir==8'h37;
    wire cvtsp = ir==8'h09;
    wire cvttp = ir==8'h26;
    wire cvtpt = ir==8'h24;
    wire cvtps = ir==8'h08;
    wire mulp = ir==8'h25;
    wire addsubp = ir[7:2]==6'h08;
    wire packed_lengths = cvtpt || cvtps || cvtsp || cvttp || divp || mulp || cmpp4 || addsubp;
    wire scan_span = ir[7:1]==7'h15;
    wire matchc = ir==8'h39;
    wire locc_skpc = ir[7:1]==7'h1d;
    // CHAR.MIC pp.549,623–624. MOVTC and MOVTUC insert a table address before
    // the destination length in the MOVC5/CMPC5 operand sequence.
    wire translate_string = ir[7:1]==7'h17;
    wire long_string = ir[7:1]==7'h16 || translate_string;
    wire movc5 = ir==8'h2c;
    wire movc3 = ir==8'h28;
    wire cmpc3 = ir==8'h29;
    wire string_three = movc3 || cmpc3;
    wire case_op = case_opcode(ir);
    wire extract_field = ir[7:1] == 7'h77;
    wire compare_field = ir[7:1] == 7'h76;
    wire find_bit = ir[7:1]==7'h75;
    wire insert_field = ir==8'hf0;
    wire zero_field = extract_field || compare_field || find_bit;
    wire jump = ir[7:1] == 7'h0b; // JSB and JMP
    wire insert_interlocked = ir[7:1]==7'h2e;
    wire remove_interlocked = ir[7:1]==7'h2f;
    wire remque = ir==8'h0f;
    wire insque = ir==8'h0e;
    wire procedure_call = ir[7:1] == 7'h7d;
    // CMT098 p.212. PUSHA uses OS.ADD, then shares PUSH's longword store.
    function automatic is_pusha(input [7:0] opcode);
        is_pusha = opcode==8'h9f || opcode==8'h3f || opcode==8'h7f || opcode==8'hdf;
    endfunction
    wire pushl = ir == 8'hdd || is_pusha(ir);
    wire probe_op = ir[7:1]==7'h06;
    wire chmx = ir[7:2]==6'h2f;
    // FLOAT.MIC pp.275–277,426–428. Only CVTLF needs rounding.
    function automatic integer_float(input [7:0] code);
        integer_float = {code[7:6],code[4:2]}==5'b01011 && code[1:0]!=3;
    endfunction
    wire cvtlf = ir==8'h4e;
    // FLOAT.MIC p.267. TSTF/TSTD consume one read operand.
    wire exact_float = integer_float(ir) && !cvtlf;
    wire float_integer = ir[7:6]==1 && ir[4:2]==2;
    wire cvtdf = ir==8'h76;
    wire cvtfd = ir==8'h56;
    // FLOAT.MIC pp.318,320,325. D arithmetic enters OS.DRED first.
    wire acbd = ir==8'h6f;
    wire poly = ir==8'h55 || ir==8'h75;
    wire emod = ir==8'h54 || ir==8'h74;
    wire dadd = ir[7:2]==6'h18;
    wire dmul = ir[7:1]==7'h32;
    wire ddiv = ir[7:1]==7'h33;
    wire double_math = acbd || dadd || dmul || ddiv;
    wire decode_double_math = stream[7:0]==8'h6f || stream[7:3]==5'h0c;
    wire cmpd = ir==8'h71;
    // FLOAT.MIC pp.292–294,429–430. SUBF flips the first sign before
    // fetching operand two and uses a separate zero/reserved check.
    function automatic float_math(input [7:0] code);
        float_math = code[7:3]==5'h08;
    endfunction
    // FLOAT.MIC pp.367–370. Limit and step use OS.FRED.
    wire acbf = ir==8'h4f;
    wire fmath = float_math(ir);
    // CMT098 pp.400-404,426-430. OS.FIDRED sends the first D
    // longword on the IRDX cycle. The initial Q order is discarded.
    // CMT098 lines 35114–5, 35551 and DEFIN.MIC FPA.ENABLE-WB5.
    // MFPR reports physical presence independently of the dispatch latch.
    reg fp_enabled;
    always @(posedge clk) begin
        if(reset || processor_init) fp_enabled <= 1;
        else if(commit && driven && word[77:76]!=3 && word[30:25]==6'h15)
            fp_enabled <= wbus[5];
    end
    wire fp_available = !fp_absent && fp_enabled;
    wire fp_cvt_enabled = WITH_FP_CVT && fp_available;
    function automatic fp_d_op(input [7:0] code);
        fp_d_op = fp_available && ((WITH_FP_MULD && code[7:1]==7'h32) || (WITH_FP_ADD && (code[7:2]==6'h18 || code==8'h71)) ||
                  (WITH_FP_DIV && code[7:1]==7'h33) || (WITH_FP_CVT && (code==8'h76 || code[7:2]==6'h1a)));
    endfunction
    function automatic fp_f_op(input [7:0] code);
        fp_f_op = fp_available && ((WITH_FP_MULF && code[7:1]==7'h22) || (WITH_FP_ADD && (code[7:2]==6'h10 || code==8'h51)) ||
                  (WITH_FP_DIV && code[7:1]==7'h23) || (WITH_FP_CVT && (code==8'h56 || integer_float(code) || code[7:2]==6'h12)));
    endfunction
    wire fp_d_entry = fp_d_op(stream[7:0]);
    wire fp_to_int = fp_cvt_enabled && float_integer;
    wire fp_int_overflow;
    wire fp_from_int = fp_cvt_enabled && integer_float(ir);
    wire fp_convert = fp_cvt_enabled && (cvtdf || cvtfd);
    // FLOAT.MIC pp.400-404. OS.FRED supplies the first F operand
    // in MDR, including expanded literals. For a second read use
    // the same group before FI dispatch. Modify requires OS.MOD.
    wire fp_f_math = fp_f_op(ir) && (fmath || ir==8'h51);
    // FLOAT.MIC pp.400-404,426-428. FI conversions use LOD.INC
    // at 00E6, 01DA or 036D. The destination byte can still be
    // absent from XB when OS.FIDRED sends its low word at IRDX.
    wire fp_conversion = fp_from_int || fp_to_int || fp_convert;
    wire float_source, mov_dest;
    wire fp_d_math = fp_d_op(ir) && (double_math || cmpd);
    wire fp_d_pair = fp_d_math && ird_count==0 &&
                     (ir[0] ? float_source : (mov_dest || mode_offset==13)) &&
                     (mode_offset!=0 || stream[3:0]<14);
    wire fp_d_first = fp_d_pair || (ird_count==0 && (cvtdf || (fp_to_int && ir[5])) && fp_cvt_enabled);
    wire fp_first = fp_d_pair || (ird_count==0 && (fp_conversion ||
                    (fp_f_math && (ir[0] ? float_source : (mov_dest || mode_offset==13)))));
    reg fp_selected;
    localparam FP_ENABLED = WITH_FP_MULF || WITH_FP_MULD || WITH_FP_ADD || WITH_FP_DIV || WITH_FP_CVT;
    // FLOAT.MIC p.404. CC_FPA uses order 5 following the data read(s).
    // FPA17 E7 decodes order 5 separately from FPAWAIT.
    // ECKAB6 line 6862 reads the CC copy with WAIT deasserted.
    wire fp_read = FP_ENABLED && fp_selected &&
                   ((word[77:76]==2 && word[19:16]==4) || (fp_convert && word[19:16]==5));
    wire fp_valid, fp_reserved, fp_divzero, fp_overflow, fp_underflow;
    wire [31:0] fp_result;
    wire subf = ir[7:1]==7'h21;
    // FLOAT.MIC pp.292,294,311,316. The four pairs share OS.MOD
    // or OS.FRED, then enter separate routines on the second IRDX.
    wire [10:0] fmath_entry = ir[2] ? (ir[1] ? 11'h095 : 11'h081) :
                                      (ir[1] ? 11'h351 : 11'h088);
    wire cmpf = ir==8'h51;
    wire fp_compare = WITH_FP_ADD && fp_available && (cmpf || cmpd);
    wire fp_compare_zero;
    wire float_test = ir==8'h53 || ir==8'h73;
    wire movd = ir==8'h70 || ir==8'h72;
    wire float_move = movd || ir==8'h50 || ir==8'h52;
    wire adawi = ir==8'h58;
    wire movq = ir==8'h7d;
    wire clrq = ir==8'h7c;
    wire ediv = ir==8'h7b;
    wire index_op = ir==8'h0a;
    wire emul = ir==8'h7a;
    wire ashq = ir==8'h79;
    wire quad = ((emod || poly) && ir[5]) || (float_integer && ir[5] && ird_count==0) || (exact_float && ir[5]) || cvtdf || cvtfd || double_math || cmpd || movd || ir==8'h73 || movq || clrq || ediv || emul || ashq;
    function automatic is_negate(input [7:0] opcode);
        is_negate = opcode==8'h8e || opcode==8'hae || opcode==8'hce;
    endfunction
    wire negate = is_negate(ir);
    function automatic is_mcom(input [7:0] opcode);
        is_mcom = opcode==8'h92 || opcode==8'hb2 || opcode==8'hd2;
    endfunction
    wire move = is_mcom(ir) || is_mova(ir) || ir == 8'h90 || ir == 8'hb0 || ir == 8'hd0;
    wire second_source = (rotl || (three_operand && !divide)) && ird_count==0;
    reg [31:0] mdr, second_mdr;
    // ECKAC3 4962–4968 and 5054–5062. When a read also sources
    // MDR, the original bus operand remains available for a retry.
    wire [31:0] mdr_source;
    wire [31:0] console_data, status_data, q;
    wire [1:0] current_mode;
    // MISQUE.MIC p.517. One word mask and no destination specifier.
    wire change_psw = ir[7:1]==7'h5c;
    wire movpsl = ir==8'hdc;
    wire mtpr = ir == 8'hda;
    wire mfpr = ir == 8'hdb;
    function automatic bit_opcode(input [7:0] opcode);
        bit_opcode = opcode >= 8'he0 && opcode <= 8'he7;
    endfunction
    wire bit_branch = bit_opcode(ir);
    function automatic clear_opcode(input [7:0] opcode);
        clear_opcode = opcode==8'h7c || opcode==8'h94 || opcode==8'hb4 || opcode==8'hd4;
    endfunction
    function automatic test_opcode(input [7:0] opcode);
        test_opcode = opcode==8'h95 || opcode==8'hb5 || opcode==8'hd5;
    endfunction
    wire clear_op = clear_opcode(ir);
    wire test_op = test_opcode(ir);
    function automatic is_widen(input [7:0] opcode);
        is_widen = opcode==8'h98 || opcode==8'h99 || opcode==8'h32;
    endfunction
    function automatic is_narrow(input [7:0] opcode);
        is_narrow = opcode==8'h33 || opcode[7:1]==7'h7b;
    endfunction
    wire narrow = is_narrow(ir);
    wire signed_widen = is_widen(ir);
    wire convert = signed_widen || ir[7:1] == 7'h4d || ir == 8'h3c;
    wire stack_mask = ir[7:1] == 7'h5d;
    function automatic acb_op(input [7:0] opcode);
        acb_op = opcode==8'h9d || opcode==8'h3d || opcode==8'hf1;
    endfunction
    wire acb = acb_op(ir);
    wire aob = ir[7:1] == 7'h79;
    wire sob = ir[7:1] == 7'h7a;
    // CONTRL.MIC p.470. CO.AOB-MEM compares Q against TEMP0
    // after the new value has been written to memory.
    wire [31:0] aob_limit = osr[7:4]==5 ? mdr : q;
    wire [31:0] aob_index = osr[7:4]==5 ? rbus : mbus;
    wire [31:0] sob_index = osr[7:4]==5 ? rbus : mdr;
    // INTLOG.MIC pp.216,218. Both entries use the decoded width.
    function automatic inc_dec(input [7:0] opcode);
        inc_dec = opcode[7] && opcode[6:5]!=3 && opcode[4:1]==4'hb;
    endfunction
    wire unary = inc_dec(ir);
    wire first_reg = mode_offset == 0 && stream[11:8] != 15;
    // OS.RED and OS.WRT2 share the same offset encoding.
    wire mov_shared = mode_offset <= 11 && mode_offset != 2 && mode_offset != 3 &&
                      !((mode_offset == 0 || mode_offset == 8) &&
                        (native ? stream[11:8] : stream[3:0]) == 15);
    wire mov_source = mov_shared || mode_offset == 2 || mode_offset == 3;
    assign mov_dest = mov_shared;
    // CMT098 p.253 CNT0 loads the destination. For a memory
    // destination CNT1 keeps OSR and uses the value saved in Q.
    // VFIELD.MIC p.452. INSV CNT1 leaves the size for LOD.INC at 0280.
`ifdef KA750_RDM
    wire maintenance_cycle=dcs_execute;
`else
    wire maintenance_cycle=0;
`endif
    // Direct control-store orders use the physical IRDX pins even for
    // opcodes with no operand handler in the native execution sequence.
    // DC622. Compatibility operands are both in the first word.
    // Preserve the word for IRDX as XB advances beyond the opcode.
    reg [15:0] cm_instruction;
    wire [7:0] cm_opcode;
    wire [3:0] cm_offset;
    wire [10:0] cm_address;
    wire cm_known;
    wire [5:0] cm_specifier;
    // DPM19 E7, ECKAB6 D4/D5. Byte forms of the two-operand
    // group and the single-operand class have the byte flag in IR3.
    // Branches, trap instructions and SWAB have byte-sized operands.
    wire cm_byte = ir[7:4]==1 || ir==8'hc3 || ir==8'hc4 ||
                   (ir[7:5]==3'b010 && ir[3] && ir[2:0]!=6) ||
                   (ir[7:6]==2'b10 && ir[3] && ir!=8'had && ir!=8'hbc);

    // EK-KA750-TD-002 Table 2-20. DST RMODE comes from the
    // latched OSR, not the next specifier in XB.
    wire dst_rmode = compatibility_mode ? osr[5:3]==0 : osr[7:4]==5;
    // KA750 TD Tables 2-8, 2-19, 2-20 and Fig. 2-45. PSL.CM selects
    // the compatibility PROM for execution as well as maintenance.
    wire cm_decode = compatibility_mode;
    always @(posedge clk) begin
        if (reset) cm_instruction<=0;
        else if (order_complete && decode) cm_instruction<=stream[15:0];
    end
    // DC622 chart 1 (IRD ADD CTL=3), KA750 TD 2.4.2.4 and
    // 2.4.2.9. Both the branch and XB use INSTR REG directly.
    // The compatibility PROM address on IR is separately encoded.
    wire [7:0] instr_reg = cm_decode ? cm_instruction[15:8] : ir;
    ka750_cm_decode cm_prom(.instruction(decode_cycle ? stream[15:0] : cm_instruction),
        .first(decode_cycle),.count(ird_count[0]),.opcode(cm_opcode),
        .specifier(cm_specifier),.offset(cm_offset),.address(cm_address),.known(cm_known));
    wire raw_irdx = maintenance_cycle && irdx;
    wire prom_inhibit;
    wire [10:0] prom_address;
    ka750_irdx_prom irdx_table(.opcode(ir),.count(ird_count[0]),.fp_enabled(fp_available),
        .register_mode(stream[7:4]==5),.inhibit(prom_inhibit),.address(prom_address));
    wire [10:0] raw_address = prom_address[10:7]==4'h2 ?
        {prom_address[10:4],mode_offset} : prom_address;
    wire destination_load = cm_decode && irdx ? ird_count==0 : raw_irdx ? !prom_inhibit : irdx && !((fp_convert || fp_from_int || fp_to_int) && fp_first) && !(float_integer && ir[5]) && !exact_float && !((emod || poly) && ir[5]) && !chmx && !change_psw && (!subf || fp_first) && (!(double_math || cmpd) || fp_d_first) && !float_test && !movpsl && !divide && !(insert_field && ird_count==1) && !cvtpl && !ashp && !packed_lengths && !crc && !editpc && !movp_or_cmpp3 && !scan_span && !matchc && !string_three && !long_string && !locc_skpc && !jump && !pushl && !low_branch && !clear_op && !convert && !mfpr && !stack_mask && !sob && !test_op && !unary && (ird_count == 0 || acb || case_op || zero_field || rotl || (three_operand && !multiply));
    wire mov_finish = ird_count == 1 && osr[7:4] != 5;
    wire register_operand = mode_offset==0 && stream[3:0]!=15;
    // KA750 TD Table 2-16, OS.WRT1 0141 -> 04D3. Mode 8 with
    // R0..R14 writes through the old pointer, then advances by D-size.
    wire write1_mode = mov_dest && (mode_offset<=1 || (mode_offset>=4 && mode_offset<=8));
    wire three_memory = three_operand && ird_count==1 && !register_operand;
    wire save_sum = three_operand && !bit_modify && but_code==6'h18 && word[70:69]==1;
    // OS.WRT1 saves the scaled index before LOD BRA replaces OSR.
    // CMT098 pp.1096–1097,1111. Register, literal and nested indexes
    // cannot serve as bases. PC immediate has a separate exception path.
    // OS.BOA and its write tables share base modes (pp.1094–1100).
    // LOD BRA selects the table in NEXT, independently of the opcode.
    wire indexed_table = osr[7:4]==4 && (word[13:0]==14'h400 || word[13:0]==14'h410 ||
                                            word[13:0]==14'h420 || word[13:0]==14'h430);
    // OS.BOA +0/+3/+C/+D are exception entries for a register,
    // literal, PC index or nested index used as an indexed base.
    wire indexed_base = mode_offset<=13 && mode_offset!=2;
    // INTLOG.MIC pp.231–232,250. DIV2 and DIV3 IRDX only select an
    // entry. Validate OS.MOD or OS.RED/WRT1 on LOD INC BRA, when
    // the XB containing the next specifier is actually available.
    wire modify_mode = (mode_offset==13 && stream[3:0]!=15) ||
                       ((mode_offset==1 || mode_offset==11 || (mode_offset>=4 && mode_offset<=10)) && mov_dest);
    wire arithmetic_load = divide || (multiply && ird_count==1) ? 1'b1 : second_source ?
                           // OS.RED 010D saves Q and loads the indexed base
                           // without incrementing CNT (CMT098 p.1092).
                           (mov_source || mode_offset==13) : memory_result ||
                           // OS.WRT1-READ.INC.4 (CMT098 p.1111) fetches the
                           // deferred address and increments the base by four.
                           (three_operand && (write1_mode ||
                                      // OS.WRT1 deferred displacement (CMT098 p.1111).
                                      ((mode_offset==9 || mode_offset==10) && !multiply && !divide) ||
                                      (mode_offset==13 && !multiply && !divide) || (mode_offset==1 && mov_dest) ||
                                      (!multiply && !divide && mode_offset==11 && stream[3:0]!=15))) ||
                           // OS.MOD 011D (p.1103) consumes the index before the base.
                           (modify ? modify_mode : register_operand);
    // MOVZ consumes the destination via LOD INC BRA at 01DE.
    // MTPR uses two OS.RED cycles followed by a no-load dispatch.
    // Check the complete IPR number and source after both reads have
    // retired. Reject faults before pushing SELECT.IPR or changing state.
    wire mode_vector = but_code == 6'h1e && word[30:25] == 6'h10;
    wire select_ipr = mode_vector && (mfpr || mtpr) && ms==18;
    // MPRCHM.MIC pp.859,863–864. Check MBZ before the register write.
    wire page_write = (mdr==16 && q[1:0]==0) || (mdr==8 && q[1:0]==0) ||
                      (mdr==9 && !(|(q & 32'hf8c00000))) ||
                      (mdr==10 && q[1:0]==0 && q>=32'h7f000000 && q<32'hff000000) ||
                      (mdr==11 && !(|(q & 32'h7fc00000))) ||
                      (mdr==12 && q[1:0]==0 && q[31:24]==0) ||
                      (mdr==13 && q[31:22]==0);
    // CHARTS.MIC internal processor register map. Keep write-only
    // registers (including SIRR, NICR and TXDB) out of the read path.
    wire ipr_readable = mdr <= 4 || (mdr >= 8 && mdr <= 13) ||
                        (mdr >= 32'h10 && mdr <= 32'h13) || mdr == 32'h15 ||
                        mdr == 32'h17 || mdr == 32'h18 ||
                        (mdr >= 32'h1a && mdr <= 32'h1e) ||
                        (mdr >= 32'h20 && mdr <= 32'h22) ||
                        (mdr >= 32'h24 && mdr <= 32'h28) ||
                        mdr == 32'h38 || mdr == 32'h3b || mdr == 32'h3d || mdr == 32'h3e;
    wire ipr_supported = current_mode == 0 &&
                         (mfpr ? ipr_readable :
                          mtpr && (mdr==59 || (mdr==61 && q[31:1]==0) ||
                                   mdr==27 || mdr==28 || (mdr==36 && q[1:0]!=3) || mdr==39 || mdr<=4 || (mdr==19 && q[2:0]<=4) || page_write || (mdr==32'h38 && q[31:1]==0) || mdr == 32'h39 || mdr == 32'h3a || mdr == 32'h3f || (mdr == 32'h11 && !(|q[31:30]) && !(|q[8:0])) ||
                                   mdr == 32'h12 || mdr == 32'h14 || (mdr == 32'h15 && q[31:16]==0 && !q[0]) ||
                                   mdr == 32'h18 || mdr == 32'h19 || mdr == 32'h25 || mdr == 32'h26 || mdr == 32'h37 ||
                                   // MPRCHM.MIC MP.MTPR.CONSOLE (line 35445) rotates
                                   // the full source into CONREGS. RXCS and TXCS
                                   // sample IE at bit 22, originally source bit 6.
                                   mdr == 32'h20 || mdr == 32'h22 || mdr == 32'h28 ||
                                   // MPRCHM.MIC pp.869-870. ID 0F functions 0,1,3
                                   // have no effect. 4 clears cold start. 2 enters BO.BOOT.
                                   (mdr == 32'h23 && (q[31:8]==0 ||
                                    (q[31:8]==15 && q[7:0]<=4))) || mdr == 32'h1e || mdr == 32'h1f));
    // 0397 checks register bit positions before any writeback.
    wire update_bit = |ir[2:1];
    // OS.VADD (CMT098 pp.1108–1109) uses byte increments for bit
    // bases and a longword increment for a deferred pointer.
    wire bit_base = register_operand || mode_offset==3 || mode_offset==12 || mode_offset==2 || mode_offset==7 || mode_offset==5 || mode_offset==9 ||
                    ((mode_offset==1 || mode_offset==4 || mode_offset==6 || mode_offset==8 ||
                      mode_offset==10 || mode_offset==11 || mode_offset==13) && stream[3:0]!=15);
    // OS.ADD is implemented for relative, displacement and deferred
    // register addresses. CALLG uses the same address modes twice.
    wire address_mode = mode_offset==1 || mode_offset==4 || mode_offset==7 || mode_offset==5 || mode_offset==6 || mode_offset==9 ||
                        ((mode_offset==8 || mode_offset==10 || mode_offset==11) && (native ? stream[11:8] : stream[3:0])!=15);
    wire address_op = stream[7:2]==6'h17 || stream[7:1]==7'h07 || stream[7:0]==8'h0b || stream[7:1]==7'h0b || stream[7:0]==8'hfa ||
                      is_pusha(stream[7:0]) || is_mova(stream[7:0]);
    // IANDE.MIC pp.971–972. Only FD fetches a second opcode.
    wire reserved_op = stream[7:1]==7'h7f || stream[7:0]==8'h57 ||
                       stream[7:0]==8'h59 || stream[7:1]==7'h2d || stream[7:0]==8'h77;
    // GA750 p.257. The IRD PROM inhibits OSR for instructions
    // without a specifier. IRD1TST bypasses the native opcode decode.
    wire disable_osr=native && !compatibility_mode &&
                     (fpd || stream[7:3]==0 || reserved_op || stream[7:2]==6'h3f);
    // CMT098 OS.FRED and OS.DRED (pp.1114–1115,1119–1121).
    // OS.FRED and OS.DRED share the pointer and auto modes. Only
    // the final transfer and direct register increment use F/D width.
    // OSR.MIC pp.1108,1113. The indexed returns at 016E and 018E
    // use OS.BOA and OS.BOA-QUAD, respectively.
    wire float_read_mode = mode_offset==1 || mode_offset==7 || mode_offset==9 ||
                           mode_offset==10 || mode_offset==11 || mode_offset==13 ||
                           (mode_offset==4 && (native ? stream[11:8] : stream[3:0])!=15);
    assign float_source = float_read_mode || mode_offset==2 || mode_offset==3 || mode_offset==5 ||
                        mode_offset==6 || (mode_offset==8 && (native ? stream[11:8] : stream[3:0])!=15) ||
                        (native ? first_reg && (!stream[5] || stream[11:8]<14) :
                                  register_operand && (!cmpd || stream[3:0]<14));
    // CMT098 OSR.MIC pp.1110–1111. OS.WRT1 entries 0140–014B
    // and 014D are shared by MOVPSL and longword result stores.
    wire long_destination = mov_dest || mode_offset==13;
    wire read_source_mode = mov_source || mode_offset==13;
    // The operand tables use offset C for a forbidden PC index.
    // OS.WRT2 offsets 2 and 3 reject immediate and literal destinations.
    wire operand_fault_slot;
    wire recognized = operand_fault_slot || (cm_decode && (native || irdx) ? cm_known : (raw_irdx || (maintenance_cycle && (but_code==6 || but_code==7))) ? 1'b1 : defer_fetch ? 1'b1 : select_ipr ? 1'b1 : native ? ((stream[7:0]==8'hdc && long_destination) ||
                               ((integer_float(stream[7:0]) || stream[7:2]==6'h2f) && read_source_mode) ||
                               ((decode_double_math || stream[7:1]==7'h2a || stream[7:1]==7'h3a || stream[7:0]==8'h4f || float_math(stream[7:0]) || (stream[7:6]==1 && stream[4:2]==2) || stream[7:2]==6'h14 || stream[7:2]==6'h1c || stream[7:0]==8'h56 || stream[7:0]==8'h76) && float_source) ||
                               (stream[7:0]==8'h7d && (((mode_offset==4 || mode_offset==11) && stream[11:8]!=15) || mode_offset==9 || mode_offset==13 || mode_offset==2 || mode_offset==3 || (mode_offset==0 && stream[11:8]<14) || mode_offset==1 || mode_offset==5 || mode_offset==6 || mode_offset==7 || (mode_offset==8 && stream[11:8]!=15) || mode_offset==10)) ||
                               stream[7:1]==7'h03 ||
                               stream[7:1]==7'h01 || stream[7:1]==7'h7e || reserved_op ||
                               // CMT098 OSR.MIC scans 1105–1106, 0122/04CD.
                               // MOVAB/W/L and PUSHAB/W/L take the inline address.
                               // XB can skip up to one longword here.
                               // OS.ADD 0120 (CMT098 p.1105) dispatches illegal register mode to IE.ADDR.MODE.
                               (address_op && (mode_offset==0 || mode_offset==3 || address_mode || mode_offset==13 ||
                                (mode_offset==2 && (is_pusha(stream[7:0]) || is_mova(stream[7:0])) && stream[7:5]!=3'b011))) ||
                               conditional || stream[7:0] == 8'h10 || stream[7:1] == 7'h18 ||
                               stream[7:0] == 8'h11 || stream[7:1] == 7'h02 || stream[7:0] == 0 || stream[7:0] == 1 ||
                               ((stream[7:0]==8'h9c || stream[7:0]==8'h58) && read_source_mode) ||
                               (stream[7:0]==8'hdb && read_source_mode) ||
                               ((bit_opcode(stream[7:0]) || stream[7:1]==7'h1d) && read_source_mode) ||
                               ((stream[7:1]==7'h17 || stream[7:1]==7'h06 || stream[7:0]==8'hda || acb_op(stream[7:0]) || is_widen(stream[7:0]) || is_narrow(stream[7:0]) || stream[7:0]==8'h0a || stream[7:1] == 7'h3d || stream[7:1] == 7'h14 || is_negate(stream[7:0]) || is_mcom(stream[7:0]) || stream[7:1]==7'h16 || stream[7:1]==7'h1a || stream[7:1]==7'h04 || stream[7:2]==6'h08 || stream[7:1]==7'h12 || stream[7:1] == 7'h13 || stream[7:1]==7'h7c || stream[7:1]==7'h1b || stream[7:1] == 7'h15 || stream[7:1] == 7'h1c || stream[7:1] == 7'h3c || stream[7:0] == 8'hf0 || stream[7:1] == 7'h75 || stream[7:1]==7'h77 || stream[7:1] == 7'h76 || stream[7:1] == 7'h4d || stream[7:0] == 8'h3c ||
                                 stream[7:1] == 7'h5c || stream[7:1] == 7'h5d || stream[7:0] == 8'h90 || stream[7:0] == 8'hb0 ||
                                 stream[7:0] == 8'hfb || stream[7:0] == 8'hdd || stream[7:0] == 8'hd0 || stream[7:1]==7'h74 || stream[7:1]==7'h79 || case_opcode(stream[7:0]) || is_compare(stream[7:0]) || test_opcode(stream[7:0]) || integer_math(stream[7:0])) && read_source_mode) ||
                               (clear_opcode(stream[7:0]) && (mode_offset==2 || mode_offset==3 || write1_mode || mode_offset==9 || mode_offset==13 || ((mode_offset==10 || mode_offset==11) && stream[11:8]!=15) || (mode_offset==1 && mov_dest)) &&
                                (stream[7:0]!=8'h7c || mode_offset!=0 || stream[11:8]<14)) || (inc_dec(stream[7:0]) && (first_reg || mode_offset==2 || mode_offset==3 || mode_offset==13 || mode_offset==1 ||
                                (mode_offset>=4 && mode_offset<=11 && mov_dest))) ||
                               (stream[7:1]==7'h7a && (mov_dest || mode_offset==13))) :
                      // OS.QRED2 (p.1118) returns via IRDX before a
                      // D conversion consumes the destination at LOD.INC.
                      irdx ? (fp_conversion && ird_count==0) || (float_integer && (ir[5] || ird_count==1 || mov_dest)) || exact_float || (cvtdf && (ird_count==1 || mov_dest)) || (cvtfd && (ird_count==1 ||
                                       (long_destination && (!register_operand || stream[3:0]<14)))) ||
                             (acbf && (ird_count==0 ? float_source : write1_mode)) ||
                             (fmath && (ird_count==1 || fp_first || (ir[0] ? float_source : write1_mode))) ||
                             poly || emod || double_math || cmpd || (cmpf && (ird_count==1 || float_source)) ||
                             (probe_op && (ird_count==1 || mov_source || mode_offset==13)) || chmx || change_psw || float_test || movpsl || (cvtlf && (ird_count==1 || mov_dest || mode_offset==13)) ||
                             // OS.RED-READ.EXIT dispatches EDIV to OS.QRED.
                             // A register pair may end at SP but cannot include PC.
                             (ediv && (ird_count==1 || (read_source_mode &&
                               (!register_operand || stream[3:0]<14) &&
                               (mode_offset!=4 || stream[3:0]!=15)))) ||
                             (float_move && (mov_finish || (register_operand ? (!movd || stream[3:0]<14) : long_destination))) ||
                             (index_op && (ird_count==1 || mov_source)) || (emul && (ird_count==1 || mov_source)) || (insert_field && (ird_count==1 || read_source_mode)) ||
                             // MOVQ uses OS.WRT2, including PC-relative deferred
                             // and autoincrement deferred pointers (0159/015B).
                             (movq && (mov_finish || (register_operand ? stream[3:0]<14 :
                                 long_destination && (mode_offset!=4 || stream[3:0]!=15)))) ||
                             cvtlp || cvtpl || ashp || packed_lengths || crc || movp_or_cmpp3 || editpc || scan_span || matchc || locc_skpc || string_three || long_string || jump || (case_op && mov_source) || (aob && (ird_count==1 || register_operand || mode_offset==13 || mode_offset==5 || mode_offset==6 || mode_offset==7 || (mode_offset==8 && mov_dest))) || (acb && (ird_count==0 ? mov_source : register_operand ||
                                 mode_offset==5 || mode_offset==6 || ((mode_offset==1 || mode_offset==8) && stream[3:0]!=15) ||
                                 (mode_offset==13 && stream[3:0]!=15))) || (ashq && (ird_count==1 ||
                                 (register_operand && stream[3:0]<14) || mode_offset==5 || mode_offset==6 || (mode_offset==8 && stream[3:0]!=15)))
                             || (ashl && (ird_count==1 || mov_source || mode_offset==13)) || (zero_field && (ird_count==0 ? mov_source || mode_offset==13 :
                                     bit_base)) ||
                             ((remove_interlocked || remque) && (ird_count==1 || mov_dest || mode_offset==13)) ||
                             ((procedure_call || insert_interlocked || insque) && (ird_count==1 || address_mode || mode_offset==13)) || pushl || low_branch || test_op ||
                             (compare && (ird_count==1 || mov_source || mode_offset==13)) ||
                             convert || mfpr || clear_op || (bit_branch && (ird_count==1 || bit_base)) ||
                             // MPRCHM.MIC p.858. Both MTPR operands are read longwords.
                             (mtpr && (ird_count==1 || mov_source || mode_offset==13)) ||
                             ((stack_mask || sob || unary) && ird_count == 0) || (arithmetic && arithmetic_load) ||
                             (rotl && (mode_offset==13 || (second_source ? mov_source : mov_dest))) ||
                             ((move || negate || narrow || adawi) && (mov_finish || (destination_load && (mov_dest || mode_offset==13)))) :
                      but_code==7 && indexed_table ? indexed_base :
                      but_code==7 && (insert_field || zero_field || bit_branch) ? (mode_offset>=4 && mode_offset<=10 &&
                          (mode_offset!=8 || stream[3:0]!=15)) :
                      but_code==7 && acb ? mode_offset==9 :
                      // CMT098 p.964. FD re-reads the second opcode into OSR.
                      but_code==7 && ir==8'hfd ? 1'b1 :
                      // Indexed OS.RED loads the base specifier without
                      // advancing the operand count (CMT098 pp.1092–1095).
                      but_code==7 && (probe_op || case_op || pushl || rotl || low_branch || adawi || unary || sob || aob || cvtlp || cvtpl || ashp || packed_lengths || crc || movp_or_cmpp3 || editpc || scan_span || matchc || string_three || long_string || narrow || move || negate || test_op || arithmetic || locc_skpc || compare || convert || jump || is_mova(ir) || is_pusha(ir) || procedure_call || insert_interlocked || insert_interlocked || remove_interlocked || insque || remque) ? (mode_offset>=5 || (is_mova(ir) && mode_offset==4 && stream[3:0]!=15)) && mode_offset<=10 &&
                          (mode_offset!=8 || stream[3:0]!=15) :
                      fp_selected && fp_conversion && but_code==6 ?
                          long_destination && (!register_operand || !(cvtfd || (fp_from_int && ir[5])) || stream[3:0]<14) :
                      exact_float && but_code==6 ? (write1_mode && (!ir[5] || mode_offset!=0 || stream[3:0]<14)) :
                      float_integer && but_code==6 ? write1_mode :
                      acbf && but_code==6 ? (ird_count==0 ? float_source : write1_mode) :
                      poly && but_code==6 ? (ird_count==0 ? mov_source : address_mode || mode_offset==13) :
                      emod && but_code==6 ? (ird_count==0 ? mov_source : ird_count==1 ? float_source : write1_mode) :
                      // FLOAT.MIC pp.400-402. The third operand enters
                      // OS.WRT1 (1110-1111), including auto and indexed modes.
                      fp_selected && (fmath || double_math) && but_code==6 && word[10:0]==11'h140 ?
                          long_destination && (!double_math || !register_operand || stream[3:0]<14) :
                      fmath && but_code==6 ? (ird_count==0 && ir[0] ? float_source : write1_mode) :
                      // FLOAT.MIC pp.320,334,346. LOD INC BRA to OS.DRED
                      // reads operand two before the separate OS.WRT1 call.
                      double_math && but_code==6 && word[10:0]==11'h180 ?
                          float_source && (!register_operand || stream[3:0]<14) :
                      // OS.DMOD (0190) accepts memory modify modes including
                      // (Rn)+. Register pairs must end before PC.
                      double_math && but_code==6 ? long_destination && (!register_operand || stream[3:0]<14) :
                      cmpd && but_code==6 ? float_source :
                      probe_op && but_code==6 ? address_mode || mode_offset==13 :
                      divide && !ir[0] && but_code==6 ? register_operand || modify_mode :
                      divide && ir[0] && but_code==6 && ird_count==0 ? read_source_mode :
                      // INTLOG pp.222,232 call OS.WRT1 (p.1111). LOD BRA
                      // checks the base separately after scaling the index.
                      (multiply || divide) && but_code==6 ? long_destination :
                      // CMT098 pp.242-244 dispatch on the signed count after OS.WRT1.
                      ashq && but_code==6 ?
                          ((register_operand && stream[3:0]<14) || mode_offset==5 ||
                           ((mode_offset==1 || mode_offset==4) && stream[3:0]!=15) ||
                           mode_offset==6 || (mode_offset==8 && stream[3:0]!=15)) :
                      // INTLOG.MIC p.240 uses OS.WRT1 (pp.1110–1111)
                      // for ASHL destinations, including indirect displacements.
                      ashl && but_code == 6 ? long_destination :
                      // INTLOG.MIC pp.233–236. Both EDIV destinations use OS.WRT1.
                      ediv && but_code==6 ? long_destination :
                      index_op && but_code==6 ? (ird_count==4 ? write1_mode : mov_source) :
                      // INTLOG.MIC pp.225–226. EMUL calls OS.RED for
                      // the addend, then OS.WRT2 for the quadword result.
                      emul && but_code==6 ? (ird_count==1 ? mov_source :
                          register_operand ? stream[3:0]<14 : address_mode) :
                      crc && but_code==6 ? (ird_count==2 ? address_mode || mode_offset==13 : mov_source) :
                      (movp_or_cmpp3 || editpc) && but_code==6 ? address_mode || mode_offset==13 :
                      ashp && but_code==6 ? (ird_count==1 || ird_count==4 ? address_mode || mode_offset==13 : mov_source) :
                      cvtlp && but_code==6 ? address_mode || mode_offset==13 :
                      cvtpl && but_code==6 ? (ird_count==0 ? address_mode || mode_offset==13 : write1_mode || (mode_offset==1 && mov_dest)) :
                      (cvtpt || cvttp) && but_code==6 ? (ird_count==2 ? mov_source : address_mode || mode_offset==13) :
                      packed_lengths && but_code==6 ? (ird_count[0] ? mov_source : address_mode || mode_offset==13) :
                      scan_span && but_code==6 ? (ird_count==2 ? mov_source : address_mode || mode_offset==13) :
                      matchc && but_code==6 ? (ird_count==1 ? mov_source : address_mode || mode_offset==13) :
                      locc_skpc && but_code==6 ? (mode_offset==13 || (ird_count==0 ? mov_source : address_mode)) :
                      // CHAR.MIC p.547 calls OS.RED for the fill and
                      // second length. Index mode enters 010D, then
                      // the base specifier is checked by LOD BRA.
                      long_string && but_code==6 && (ird_count==1 || (translate_string ? ird_count==3 : ird_count==2)) ? mov_source || mode_offset==13 :
                      // OS.ADD immediate supplies the address of the
                      // inline byte to either compare operand (pp.1105–1106).
                      (long_string || string_three) && but_code==6 && (ird_count==0 || cmpc3 || ir==8'h2d) && mode_offset==2 ? 1'b1 :
                      (long_string || string_three) && but_code==6 ? address_mode || mode_offset==9 || mode_offset==10 || mode_offset==13 :
                      compare_field && but_code == 6 ? read_source_mode :
                      // VFIELD.MIC scan 448. 0280 reads size via OS.RED,
                      // including indexed 010D (scan 1092). Only the base uses OS.VADD.
                      insert_field && but_code==6 ? (ird_count==1 ? read_source_mode : bit_base) :
                      // VFIELD.MIC pp.438–445 uses OS.WRT1 for the
                      // longword destination, including (SP) at 148.
                      (find_bit || extract_field) && but_code==6 ? long_destination :
                      // CMT098 MPRCHM.MIC pp.870,879. MFPR takes a
                      // longword register number and calls OS.WRT1 for dst.
                      !((convert || mfpr) && but_code == 6) || mov_dest || mode_offset==13);
    wire use_q = (compare_field || case_op) ? 1'b0 : compare ? osr[7:4]!=5 : (ir[0] && !sbwc) || memory_result || (adawi && word[24:20]==5'h1b);
    wire [10:0] math_target = ir[4:1]==6 ? (three_memory ? 11'h08f : use_q ? 11'h279 : 11'h277) :
                                      bit_modify ? (three_memory ? (ir[1] ? 11'h0cf : 11'h0af) :
                                         use_q ? (ir[1] ? 11'h291 : 11'h28b) :
                                                 (ir[1] ? 11'h28e : 11'h27f)) :
                                      three_memory ? (ir[1] ? 11'h06f : 11'h04f) :
                                      sbwc ? (use_q ? 11'h271 : 11'h26e) :
                                      ir == 8'hd8 ? (use_q ? 11'h231 : 11'h22e) :
                                      ir[1] ? (use_q ? 11'h25b : 11'h251) :
                                      (use_q ? 11'h23d : 11'h237);
    // CMT098 pp.211 and 1116–1118. QRED saves the low half in
    // TEMP1. OS.WRT saves the high half in Q for a memory destination.
    // PRLDSV.MIC p.906. OS.RED reads the mode and length.
    // PR.PROBEX.SUB loads the base separately through OS.ADD.
    wire [10:0] next_operand =
                              // FI.CVTDFD sends MDR and loads the destination via OS.WRT1.
                              // FLOAT.MIC pp.426-428 share the three-operand
                              // arithmetic memory entry and result transfer.
                              fp_to_int && fp_first ? 11'h0e6 :
                              fp_to_int && fp_selected && ird_count==1 ? 11'h0e7 :
                              fp_from_int && fp_first ? (ir[5] ? 11'h1da : 11'h0e6) :
                              fp_from_int && fp_selected && ird_count==1 ? (ir[5] ? 11'h1db : 11'h0e7) :
                              fp_convert && fp_first ? 11'h36d :
                              fp_convert && fp_selected && ird_count==1 ? (cvtdf ? 11'h36e : 11'h1ec) :
                              fp_d_pair && !register_operand ? {ir[0] ? 7'h1b : 7'h1c,mode_offset} :
                              fp_f_math && fp_first && !register_operand ? {ir[0] ? 7'h16 : 7'h11,mode_offset} :
                              // FLOAT.MIC p.403. CMPD shares the final MBUS
                              // transfer and CCOP2 read with CMPF.
                              fp_compare && fp_first ? (register_operand ? (cmpd ? 11'h1e6 : 11'h36b) :
                                                        (cmpd ? 11'h1b8 : 11'h108)) :
                              fp_compare && fp_selected && ird_count==1 ? 11'h36c :
                              fp_d_first ? (register_operand ? (ir[0] ? 11'h367 : 11'h0ec) :
                                            (ir[0] ? 11'h1b8 : 11'h1c8)) :
                              fp_d_op(ir) && fp_selected && ird_count==1 ? (ir[0] ? 11'h1da : 11'h35e) :
                              fp_first ? (register_operand ? (ir[0] ? 11'h0dc : 11'h35c) :
                                          (ir[0] ? 11'h108 : 11'h118)) :
                              fp_f_op(ir) && fp_selected && ird_count==1 ? (ir[0] ? 11'h0e6 : 11'h35d) :
                              probe_op ? (ird_count==0 ? {7'h10,mode_offset} :
                                             ir[0] ? 11'h332 : 11'h32a) :
                              change_psw ? (ir[0] ? 11'h29e : 11'h292) :
                              chmx ? 11'h3c6 + {9'b0,ir[1:0]} : movpsl ? 11'h3a9 :
                              ediv ? (ird_count==0 ? {7'h17,mode_offset} : 11'h064) :
                              // MISQUE.MIC pp.508–509. Read subscript and low
                              // before MS.INDEX fetches the four remaining operands.
                              index_op ? (ird_count==0 ? {7'h10,mode_offset} : 11'h318) :
                              emul ? (ird_count==0 ? {7'h10,mode_offset} : 11'h004) :
                              insert_field ? (ird_count==0 ? {7'h10,mode_offset} : 11'h280) :
                              // CMT098 p.427. The base CPU uses OS.RED, OS.WRT2, FP.CVTLF.
                              // CMT098 pp.426–427. D conversion calls OS.WRT1 internally.
                              float_integer ? (ir[5] ? (ird_count==1 ? 11'h33d : ir[1:0]==3 ? 11'h074 : 11'h068) :
                                  ird_count==0 ? {7'h15,mode_offset} : ir[1:0]==3 ? 11'h0cc : 11'h0c6) :
                              exact_float ? (ird_count==0 ? 11'h0b2 : 11'h339) :
                              cvtlf ? (ird_count==0 ? {7'h15,mode_offset} : 11'h0bc) :
                              // FLOAT.MIC pp.287,426. OS.WRT2 saves the low fraction in Q.
                              cvtdf ? (ird_count==0 ? {7'h15,mode_offset} : 11'h341) :
                              cvtfd ? (ird_count==0 ? 11'h01f : 11'h0ad) :
                              // The third operand returns from OS.DMOD to 00A2 via the stack.
                              acbd ? (ird_count==0 ? 11'h359 : 11'h0a0) :
                              // FLOAT.MIC pp.332,334. MULD2 modifies operand two,
                              // MULD3 reads it and stores via OS.WRT1.
                              // FLOAT.MIC pp.344,346. DIVD shares the MULD unpack path.
                              // FLOAT.MIC pp.376,393. Degree is a word, the coefficient table an address.
                              poly ? (ir[5] ? (ird_count==0 ? 11'h35a : 11'h35b) :
                                      (ird_count==0 ? {7'h10,mode_offset} : 11'h1e1)) :
                              // FLOAT.MIC pp.352,359. EMODD parses its first D operand before the extension.
                              emod ? (ir[5] ? (ird_count==0 ? 11'h0d2 : 11'h2c0) :
                                      (ird_count==0 ? {7'h10,mode_offset} : 11'h1d2)) :
                              ddiv ? (ird_count==1 ? 11'h0e8 : ir[0] ? 11'h0d8 : 11'h0d4) :
                              dmul ? (ird_count==1 ? 11'h0c0 : ir[0] ? 11'h0c8 : 11'h0b8) :
                              dadd ? (ird_count==1 ? 11'h0a2 :
                                      ir[1] ? (ir[0] ? 11'h357 : 11'h356) :
                                              (ir[0] ? 11'h0b4 : 11'h0a8)) :
                              cmpd ? (ird_count==0 ? 11'h331 : 11'h335) :
                              acbf ? (ird_count==0 ? {7'h16,mode_offset} : 11'h0e0) :
                              fmath ? (ird_count==1 ? fmath_entry :
                                      subf ? (ir[0] ? 11'h349 : 11'h345) :
                                      {ir[0] ? 7'h16 : 7'h11,mode_offset}) :
                              cmpf ? (ird_count==0 ? {7'h16,mode_offset} : 11'h0a6) :
                              float_test ? (ir[5] ? 11'h32d : 11'h329) :
                              // FLOAT.MIC pp.262–265. OS.WRT2 saves MDR in Q
                              // before address calculation. MEM restores MDR.
                              float_move && mov_finish ? (movd ? 11'h315 : ir[1] ? 11'h31d : 11'h30d) :
                              float_move && !register_operand ? {7'h15,mode_offset} :
                              float_move ? (movd ? (ir[1] ? 11'h062 : 11'h060) :
                                             (ir[1] ? 11'h325 : 11'h311)) :
                              // INTLOG.MIC pp.209,249. OS.WRT2 saves the source in Q.
                              narrow ? (mov_finish ? 11'h0ae : register_operand ? 11'h0ce : {7'h15,mode_offset}) :
                              adawi ? (mov_finish ? 11'h24e : register_operand ? 11'h247 : {7'h15,mode_offset}) :
                              movq ? (mov_finish || register_operand ? 11'h1e5 : {7'h15,mode_offset}) :
                              jump ? (ir[0] ? 11'h396 : 11'h3a4) :
                              // INTLOG.MIC pp.240–244. QRED saves the low word
                              // in TEMP1 and leaves the high word in MDR.
                              ashq ? (ird_count==0 ? {7'h17,mode_offset} : 11'h092) :
                              ashl ? (ird_count==0 ? {7'h10,mode_offset} : 11'h092) :
                              // FLOAT.MIC pp.421,426. OS.ADD, OS.RED, then two pushed operands.
                              crc ? (ird_count==0 ? 11'h381 : 11'h224) :
                              movp_or_cmpp3 ? (ird_count==0 ? 11'h3b7 : 11'h312) :
                              editpc ? (ird_count==0 ? 11'h3c1 : 11'h2bc) :
                              // DECIMAL.MIC p.767. Push DS.ASHP+1 and thread the five remaining operands.
                              ashp ? (ird_count==0 ? 11'h326 : 11'h2b4) :
                              cvtlp ? (ird_count==0 ? {7'h10,mode_offset} : 11'h31e) :
                              cvtpl ? (ird_count==0 ? 11'h3ba : 11'h3bb) :
                              cvtsp ? (ird_count==0 ? 11'h3bf : 11'h2a8) :
                              cvttp ? (ird_count==0 ? 11'h3bd : 11'h368) :
                              cvtpt ? (ird_count==0 ? 11'h3bc : 11'h360) :
                              cvtps ? (ird_count==0 ? 11'h3be : 11'h2a4) :
                              (cmpp4 || (addsubp && !ir[0])) ? (ird_count==0 ? 11'h3b9 : 11'h27c) :
                              (divp || mulp || (addsubp && ir[0])) ? (ird_count==0 ? 11'h288 : 11'h294) :
                              scan_span ? (ird_count==0 ? 11'h3b4 : 11'h274) :
                              matchc ? (ird_count==0 ? 11'h3b6 : 11'h320) :
                              locc_skpc ? (ird_count==0 ? 11'h3b5 : 11'h30a) :
                              // CHAR.MIC p.547. Two IRDX entries lead into
                              // three successive specifier calls through the microstack.
                              translate_string ? (ird_count==0 ? 11'h3b2 : 11'h3b3) :
                              long_string ? (ird_count==0 ? 11'h3af : 11'h3b1) :
                              string_three ? (ird_count==0 ? 11'h3ae : 11'h302) :
                              case_op ? (ird_count==0 ? {7'h10,mode_offset} :
                                         register_operand ? 11'h3a3 : 11'h2af) :
                              zero_field ? (ird_count==0 ? {7'h10,mode_offset} : compare_field ? (ir[0] ? 11'h24f : 11'h26f) : find_bit ? (ir[0] ? 11'h1ef : 11'h0ef) : ir[0] ? 11'h20f : 11'h22f) :
                              // MISQUE.MIC pp.518–519,537. Two OS.ADD specifiers.
                              // MISQUE.MIC pp.536–537. The register form supplies
                              // a sentinel VA while Q takes the header address.
                              remove_interlocked ? (ird_count==1 ? (ir[0] ? 11'h2ca : 11'h2ba) :
                                  register_operand ? (ir[0] ? 11'h3ad : 11'h3ac) : {7'h15,mode_offset}) :
                              remque ? (ird_count==1 ? 11'h2a2 :
                                         register_operand ? 11'h3ab : {7'h15,mode_offset}) :
                              (procedure_call || insert_interlocked || insque) ? (ird_count==0 ? {7'h12,mode_offset} :
                                                            insert_interlocked ? (ir[0] ? 11'h2b2 : 11'h2ac) :
                                                            insque ? 11'h3aa : 11'h3a5) :
                              pushl ? 11'h206 :
                              low_branch ? (ir[0] ? 11'h39e : 11'h39d) :
                              compare && ir[1] ? (ird_count==1 ? 11'h00a :
                                         register_operand ? 11'h04e : {7'h10,mode_offset}) :
                              compare ? (ird_count==1 ? 11'h052 :
                                         register_operand ? 11'h06e : {7'h10,mode_offset}) :
                              // CMT098 pp.461–464. OS.VADD returns the memory
                              // base via IRDX, preserving the original bit position.
                              bit_branch ? (ird_count==1 ? 11'h287 :
                                            register_operand ? 11'h397 : ir[2:1]==3 ? 11'h0ff : update_bit ? 11'h0df : 11'h0bf) :
                              mfpr ? (ird_count == 0 ? 11'h398 : 11'h0ee) :
                              test_op ? 11'h08e : clrq ? 11'h22a : clear_op ? 11'h221 :
                              convert ? (ird_count == 0 ? (signed_widen ? 11'h0e5 : 11'h1de) : 11'h0ee) :
                              mtpr ? (ird_count == 0 ? {7'h10,mode_offset} : 11'h390) :
                              acb ? (ird_count==0 ? {7'h10,mode_offset} : register_operand ? 11'h39f : 11'h28f) :
                              aob ? (ird_count==0 && !register_operand ? {7'h11,mode_offset} : 11'h3a1) :
                              sob ? 11'h3a2 : stack_mask ? (ir[0] ? 11'h3a6 : 11'h3a7) : second_source ? {7'h10,mode_offset} :
                              rotl ? (register_operand ? 11'h211 : 11'h00f) :
                              // CMT098 pp.222,254. Both register and memory
                              // forms need Q and MDR before entering IL.MUL2.
                              // INTLOG.MIC pp.231–232,250. Load the divisor
                              // before OS.MOD replaces MDR with the dividend.
                              // DIV3 saves the dividend in Q and calls OS.WRT1.
                              divide && ir[0] ? (ird_count==1 ? 11'h08c :
                                        ir[6:5]==0 ? 11'h2cd : ir[6:5]==1 ? 11'h301 : 11'h305) :
                              divide ? (ird_count==1 ? 11'h309 :
                                        ir[6:5]==0 ? 11'h2b9 : ir[6:5]==1 ? 11'h2bf : 11'h2c9) :
                              multiply && ir[0] ? 11'h040 :
                              multiply ? (ird_count==0 ? {7'h11,mode_offset} : 11'h297) :
                              modify ? {7'h11,mode_offset} :
                              arithmetic ? math_target : unary ? (ir[0] ? 11'h265 : 11'h243) :
                              // INTLOG.MIC p.210. Q holds the source after OS.WRT2.
                              is_mcom(ir) ? (mov_finish ? 11'h1af : mode_offset==0 ? 11'h1bf : {7'h15,mode_offset}) :
                              negate ? (mov_finish ? 11'h1cf : mode_offset==0 ? 11'h1d0 : {7'h15,mode_offset}) :
                              mov_finish ? 11'h0ee : mode_offset == 0 ? 11'h0f1 : {7'h15,mode_offset};
    // DC622 restart decode. FPD selects an independent PROM bank
    // and inhibits OSR. ECKAB 0C4, both banks, and CMT098 CHAR.MIC
    // pp.604–624. Reserved combinations enter IE.OPCOD.DEC.
    function automatic [10:0] restart_address(input [7:0] op, input fp);
        case(op)
            8'h08,8'h09,8'h24,8'h26: restart_address=11'h378;
            8'h0b: restart_address=11'h278;
            8'h20,8'h21,8'h22,8'h23,8'h25,8'h34,8'h35,8'h37,8'hf8:
                restart_address=11'h380;
            8'h27: restart_address=11'h350;
            8'h28,8'h2c,8'h2e,8'h2f: restart_address=11'h328;
            8'h29,8'h2d: restart_address=11'h330;
            8'h2a,8'h2b: restart_address=11'h338;
            8'h36: restart_address=11'h358;
            8'h38: restart_address=11'h388;
            8'h39: restart_address=11'h348;
            8'h3a,8'h3b: restart_address=11'h340;
            8'h55: restart_address=fp ? 11'h240 : 11'h200;
            8'h75: restart_address=fp ? 11'h258 : 11'h220;
            8'hfc: restart_address=11'h2c8;
            8'hfd: restart_address=11'h3f0;
            default: restart_address=11'h3b0;
        endcase
    endfunction
    wire [10:0] dispatch = cm_decode ? cm_address : raw_irdx ? raw_address : irdx ? next_operand :
                           fpd ? restart_address(stream[7:0],fp_available) :
                           stream[7:0]==8'hdc ? {7'h14,mode_offset} :
                           // PRLDSV.MIC. LDPCTX and SVPCTX are kernel-only.
                           // A privilege fault stacks the opcode PC (SCBB+10).
                           stream[7:1]==7'h03 && current_mode!=0 ? 11'h3b0 :
                           stream[7:0]==8'h06 ? 11'h3a0 :
                           stream[7:0]==8'h07 ? 11'h3a8 :
                           stream[7:0]==8'h02 ? 11'h3b8 :
                           stream[7:0]==8'h03 ? 11'h308 :
                           stream[7:0]==8'hfc ? 11'h2c8 :
                           reserved_op ? 11'h3b0 :
                           stream[7:0]==8'hfd ? 11'h3c0 :
                           // ECKAB IRD1 tables (pp.975–976). Extended multiply
                           // and polynomial decode also select the FP operand group.
                           (fp_d_entry || (fp_available && stream[7:1]==7'h3a && mode_offset==0)) ? {7'h1b,mode_offset} :
                           fp_available && stream[7:0]==8'h54 && mode_offset==0 ? 11'h100 :
                           fp_f_op(stream[7:0]) &&
                           (mode_offset==0 || mode_offset==8) ? {7'h10,mode_offset} :
                           (decode_double_math || stream[7:1]==7'h3a || stream[7:2]==6'h1c || stream[7:2]==6'h1a || stream[7:0]==8'h76) ? {7'h18,mode_offset} :
                           (stream[7:1]==7'h2a || stream[7:0]==8'h4f || float_math(stream[7:0]) || stream[7:2]==6'h14 || stream[7:2]==6'h12 || stream[7:0]==8'h56) ? {7'h16,mode_offset} :
                           stream[7:0]==8'h7d ? {7'h17,mode_offset} :
                           address_op ? {7'h12,mode_offset} :
                           conditional ? {8'h0b,mode_offset[2:0]} :
                           clear_opcode(stream[7:0]) ? {7'h14,mode_offset} :
                           stream[7:0] == 8'h10 ? {8'h3f,mode_offset[2:0]} :
                           stream[7:0] == 8'h31 ? {8'h13,mode_offset[2:0]} :
                           stream[7:0] == 8'h30 ? {8'h43,mode_offset[2:0]} :
                           stream[7:0] == 8'h11 ? {8'h0f,mode_offset[2:0]} :
                           inc_dec(stream[7:0]) ? {7'h11,mode_offset} :
                           // OS.SOB (CMT098 p.1125) fetches the displacement
                           // directly in register mode, bypassing OS.MOD.
                           stream[7:1] == 7'h7a ? (mode_offset==0 ? 11'h1a0 : {7'h11,mode_offset}) :
                           stream[7:0] == 4 ? 11'h2b8 :
                           stream[7:0] == 5 ? 11'h2a0 :
                           stream[7:0] == 0 ? 11'h310 :
                           stream[7:0] == 1 ? 11'h300 : {7'h10,mode_offset};
    assign operand_fault_slot = !cm_decode && !maintenance_cycle &&
        (((native || irdx) && dispatch[10:8]==3'b001 &&
          (dispatch[3:0]==12 ||
           (dispatch[7:4]==2 && (dispatch[3:0]==0 || dispatch[3:0]==3)) ||
           ((dispatch[7:4]==1 || dispatch[7:4]==4 ||
                                 dispatch[7:4]==5) && dispatch[3:1]==1))) ||
         (but_code==6 && word[13:8]==1 && (mode_offset==12 ||
          (word[7:4]==2 && (mode_offset==0 || mode_offset==3)) ||
          ((word[7:4]==4 || word[7:4]==5) && mode_offset[3:1]==1))));
    wire operand = but_code == 6 || but_code == 7 || destination_load;
    // Binary arithmetic needs the next specifier to choose the order.
    wire fp_inspect = !raw_irdx && irdx && ird_count==0 && (fp_d_math || fp_f_math);
    wire consume_stream = ms == 5'h17 || decode || (operand && !cm_decode);
    wire stream_op = consume_stream || fp_inspect;
    wire [1:0] operand_size;
    wire size_known;
    // Quadword transfers issue two distinct longword CMI references.
    wire [1:0] register_size = cm_decode && word[41:40]==3 ? {1'b0,!cm_byte} :
                               word[41:40]==3 && size_known ? operand_size : word[41:40];
    // ASHQ reads a byte count through OS.RED before OS.QRED reads the quadword.
    wire [1:0] dsize = !cm_decode && quad && !(ashq && ird_count==0) && word[41:40]==3 &&
                       (word[24:20]==5'h10 || word[24:20]==5'h14 || word[24:20]==5'h1a) ? 2'd2 : register_size;
    // EK-KA750-TD-002 table 2-21. A displacement can be sized
    // independently of the actual load or store that follows it.
    wire disp = ms == 5'h17 && !word[33] && osr[7:5] >= 5;
    // OS.QRED-AUTO.INC (CMT098 p.1117) reads one longword
    // while incrementing the source and recording rollback by eight.
    wire [1:0] stream_size = disp ? osr[6:5] - 2'd1 : register_size;
    wire [2:0] bytes = decode_cycle ? 3'd2 : fp_inspect || operand || (!word[33] && !disp) ? 3'd1 :
                       stream_size == 0 ? 3'd1 : stream_size == 1 ? 3'd2 : 3'd4;
`ifdef KA750_RDM
    // DPM19 and KA750 TD scan 221. ISIZE uses 01/10/11 for
    // byte/word/long. DPM21 samples the active-low pins.
    // DPM21 and ECKAB 3541, 3672-3673. IRD1TST also loads the
    // instruction register and OSR, but does not dispatch an opcode.
    assign probe_ird1=decode_cycle;
    assign probe_fetch=decode_cycle && !defer_fetch;
    assign probe_ld_osr_l=!((probe_fetch && !disable_osr) || operand);
    assign probe_xb=ms==5'h17 && word[77:76]!=3;
    // ECKAC 006, lines 835 and 944. The VBUS strobe captures
    // active-low MBUS 15 while the current order reads the MDR.
    assign probe_mbus15_l=!mbus[15];
    // UBI15 E16, ECKAC 5110-5120. Probe the active-low MISC
    // decodes before qualifying the actual cache or TB write.
    assign probe_dinh_l = !bus_inhibit;
    assign probe_force_tb_l=word[75:71]!=5'h1e;
    assign probe_force_cache_l=!force_parity;
    assign probe_cm=compatibility_mode;
    assign probe_dst_rmode=dst_rmode;
    assign probe_dsize=dsize;
    // TD tables 2-21 and 2-34, DPM19 E32/E33. Quad uses a
    // longword on XB. DISP is visible even when MSRC is not XB.
    wire [1:0] disp_isize=osr[7] ? osr[6:5] : 2'd0;
    wire [1:0] idep_isize=register_size[1] ? 2'd3 : register_size+2'd1;
    assign probe_isize_l=~(word[33] && !word[76] ? idep_isize : disp_isize);
`endif
    wire [31:0] fetch_address, data_address;
    wire lock_expired,data_response;
    reg lock_waiting,lock_return;
    wire lock_blocked;
    wire data_request, data_write;
    wire relative_pc = word[30:25] == 6'h2c;
    // EK-KA750-TD-002 scan 118, ECKAB 066 lines 657-662.
    // RET.DINH suppresses the next order's bus and D clock. The
    // sequencer, PC, IR and OSR still advance, even on a retry.
    // XB lookup precedes the D stage in this pipeline. A miss before
    // issue has no completed destination to suppress on return. Track
    // that distinction through nested microcode calls.
    reg [15:0] before_issue;
    wire retire;
    assign order_complete = commit || (return_inhibit && retire);
    always @(posedge clk) begin
        if (reset || external_enable || processor_init) return_inhibit <= 0;
        else if (order_complete) return_inhibit <= but_code == 3 && !word[14] && !before_issue[depth];
    end
    wire load_pc = order_complete && driven && (word[30:25] == 6'h24 || relative_pc);
    // KA750 TD pp.2-57–60. BUT service inhibits the microinstruction
    // following IRD1. The timer routine rewinds PCBACK and repeats IRD1.
    wire [3:0] vector_bits;
    wire timer_drive, timer_service, timer_irq, trap;
    reg but_service;
    wire active_cycle = advance && !reset && !external_enable && present;
    // DC610 pp.92–93. Native overflow classes are products of IR
    // bits, independent of the microinstruction that supplies V.
    wire dv_op,iv_op;
    ka750_overflow_decode overflow_decode(.ir(ir),.dv_op(dv_op),.iv_op(iv_op));
    reg overflow_pending,atcr_decimal;
    // MP01269 FPA21 DC643 and KA750 TD tables 2-63/64. Integer
    // overflow requests service, whereas a fault drives UTR on read.
    reg fp_trap_pending;
    reg [2:0] fptcr;
    wire read_fptcr=FP_ENABLED && !fp_absent && !word[76] && word[30:25]==6'h03;
    wire fp_trap_vector=active_cycle && but_service && !overflow_pending &&
                        fp_trap_pending && !parity_error;
    wire arithmetic_vector=active_cycle && but_service && overflow_pending && !parity_error;
    wire timer_vector = active_cycle && but_service && !overflow_pending && !fp_trap_pending && timer_service && !parity_error;
    // KA750 TD pp.2-58,2-60, GA750 p.161 and IANDE.MIC p.909.
    // INT asserts UVECT 0 with DO SRVC for a software request.
    // The higher-priority interval timer overflow trap uses 0014.
    wire console_irq;
    // DC617 Tables 5/6, MP01024 DPM14/17. Console halt follows
    // timer service, but precedes interrupts. Trace is lowest priority.
    // VARM scan 256. An empty XB alone is a stall. Intercept only
    // a target translation fault that would otherwise discard TP.
    wire target_fault;
    wire trace_fetch = native && target_fault && !defer_fetch && trace_pending &&
                       !but_service && word[32:25]==8'h02 && word[24:20]==7;
    wire service_window=active_cycle && (but_service || trace_fetch) && !overflow_pending && !fp_trap_pending && !timer_service && !parity_error;
    wire halt_vector=service_window && console_halt;
    // MP01024 MIC05, MIC18 E1, UBI03 E130/E17 and UBI15 E130/E87.
    // An I/O operand cycle masks INT PEND until INSTR FETCH. The
    // interrupt request latches in DC630 remain live behind the gate.
    reg interrupt_inhibit;
    always @(posedge clk) begin
        if(reset || processor_init || (order_complete && decode_cycle && !defer_fetch))
            interrupt_inhibit<=0;
        else if(memory_request && !prefetch && &memory_address[23:20])
            interrupt_inhibit<=1;
    end
    wire int_check=service_window && !console_halt && !interrupt_inhibit;
    // KA750 TD pp.309,326,329 and IANDE.MIC pp.909,935.
    // TOK service and the maskable IPL 18 interrupt are separate.
    // TD scan 329. INT PENDING is visible before the IRD1 service
    // window. ECKAB 07A samples it again via BUT/INT-TIMSERV.
    // UBI15 E127 and UBI14 E132/E65 (TD p.64). Only M clocks
    // advance the synchronizer. RSBC enables the pulse path on
    // the same edge that can retire the first ACLO sample.
    reg aclo_sample, aclo_previous, power_armed, power_pending;
    wire rsbc = commit && word[77:76]!=3 && word[75:71]==5'h1b;
    // MP01024 (Apr85) UBI03 E66 and E17. RSBC and RTUT both
    // assert RTUT DINH L for the next bus cycle. RSBC alone does
    // not discard the sequencer's next order.
    always @(posedge clk)
        if(reset || processor_init || trap) rsbc_inhibit<=0;
        else if(order_complete) rsbc_inhibit<=rsbc;
    // TD pp.215,229,330. A corrected CMI response supplies data,
    // sets BER<0> and requests IPL 1A independently of the BER latch.
    wire corrected_response = WITH_ECC && memory_corrected;
    reg crd_pending, crd_seen;
    // KA750 TD pp. 326, 330 (WEIR). Writes report a bus failure
    // asynchronously, independent of the MDR read-fault path.
    reg we_pending;
    wire we_request=we_pending && ipl<5'h1d;
    wire crd_request = crd_pending && ipl<5'h1a;
    wire power_request = power_pending && ipl<5'h1e;
    // KA750 TD table 2-61. IANDE.MIC p.957 uses MICRO VECTOR?
    // after rollback, outside the normal IRD service window.
    wire [4:0] bus_ipl = {3'b101,br_level};
    wire [2:0] irq_code = power_request ? 3'd7 : we_request ? 3'd6 :
        crd_request ? 3'd4 : timer_irq && ipl < 5'h18 ? 3'd3 :
        |br5_vector && ipl < bus_ipl ? 3'd2 : console_irq && ipl < 5'h14 ? 3'd1 : 3'd0;
    // IANDE.MIC p.916, IE.CLEAR.INT. A retired MICRO VECTOR?
    // acknowledges the selected source even outside DO SRVC.
    wire micro_vector = but_code==6'h1e && word[30:25]==6'h02 && word[24:20]==7;
    wire vector_ack = commit && micro_vector && !trap;
    wire power_vector = int_check && power_request;
    wire irq_pending=!interrupt_inhibit && (power_request || we_request || crd_request || (timer_irq && ipl<5'h18) || (|br5_vector && ipl<bus_ipl) ||
                     (console_irq && ipl<5'h14) || software_level>ipl);
    wire we_vector=int_check && !power_request && we_request;
    wire crd_vector = int_check && !power_request && !we_request && crd_request;
    always @(posedge clk) begin
        if(reset || processor_init) crd_pending<=0;
        else if(corrected_response) crd_pending<=1;
        else if(crd_vector || (vector_ack && irq_code==3'd4)) crd_pending<=0;
    end
    wire interval_vector = int_check && !power_request && !we_request && !crd_request && timer_irq && ipl < 5'h18;
    // UI750 pp.71–74. A nonzero vector requests BR5 (IPL 15).
    wire ubi_vector = int_check && !power_request && !we_request && !crd_request && !interval_vector && |br5_vector && ipl < bus_ipl;
    wire console_vector = int_check && !power_request && !we_request && !crd_request && !interval_vector && !ubi_vector && console_irq && ipl < 5'h14;
    wire software_vector = int_check && !power_request && !we_request && !crd_request && !interval_vector && !ubi_vector && !console_vector && software_level > ipl;
    wire int_vector = power_vector || we_vector || crd_vector || software_vector || console_vector || ubi_vector || interval_vector;
    wire trace_vector=int_check && !int_vector && trace_pending;
    wire service_vector = arithmetic_vector || fp_trap_vector || timer_vector || halt_vector || int_vector || trace_vector;
`ifdef KA750_RDM
    assign probe_service=service_vector;
    assign probe_irq_l=!irq_pending;
    assign probe_timer_l=!timer_irq;
    // ECKAC 005 and 02A lines 7012-18. MIC drives the vector
    // and active-low trap line. The DPM selects the vector on a trap.
    assign probe_init_l=!processor_init;
    assign probe_trap=trap;
    // MP01024 MIC04 serial order. Position 08 samples the MSB.
    // ECKAC 02A samples A and ECKAB 07A samples B (TD table 2-61).
    // ECKAC3 1967–1974, 2038–2067, 2917–2923. ACV drives the same
    // status onto MIC04 as the low bits of the microbranch.
    wire [3:0] visible_vector = !trap && (pte_branch || probe) ? branch_mask[3:0] : int_vector ?
        {1'b1, irq_code} : vector_bits;
    assign probe_vector={visible_vector[0],visible_vector[1],visible_vector[2],visible_vector[3]};
    assign probe_halt=console_halt;
`endif
    // FPA17 E27 and E28. IRD1TEST dispatch precedes the first
    // operand by an M clock (ECKAB6 5908,5920,6858,7006).
    reg fp_starting;
    always @(posedge clk)
        if(reset || processor_init || external_enable) fp_starting<=0;
        else if(commit) fp_starting<=maintenance_cycle && decode;

    wire fp_fault = fp_read && fp_valid &&
                        (fp_reserved || fp_divzero || (!fp_compare && (fp_overflow || (fp_underflow && psw_controls[2]))));
    // CMT098 MPRCHM scans 855, 873. Fold the SELECT.IPR failure
    // exits into the original fault entries. Privilege takes priority.
    reg response_fault, mdr_fault, bus_error;
    reg response_parity, cache_check, uncorrectable, lost_error;
    wire ipr_fault = active_cycle && !service_vector && !parity_error &&
                     select_ipr && !ipr_supported && !mdr_fault;
    wire [13:0] ipr_vector = current_mode!=0 ? 14'h3b0 : 14'hff8;
    // Suppress WRITE.NOTREG and fetch throughout FPAWAIT.
    wire run = !ipr_fault && active_cycle && !service_vector && !(fp_read && !fp_valid);
    always @(posedge clk)
        if(reset || external_enable || (trap && fp_fault) || (commit && native)) fp_selected<=0;
        // MP01269 L0001 FPA17 E28/E33. IRD1TEST also starts
        // the accelerator from XB. DCS can send operands directly
        // without following the native IRDx specifier sequence.
        else if(commit && maintenance_cycle && decode)
            fp_selected<=fp_f_op(stream[7:0]) || fp_d_op(stream[7:0]) ||
                         (WITH_FP_MULF && fp_available && stream[7:0]==8'h54);
        else if(commit && irdx && ird_count==0) fp_selected<=fp_first;
    generate if(FP_ENABLED) begin: accelerator
        // The final FPA read can dispatch the next opcode. A following
        // 01B3 immediately sends LITNXT, leaving no idle cycle to drop
        // the previous valid result. Retire it on the IRD1 edge itself.
        wire end_order = fp_starting || (trap && fp_fault) || (commit && (native || (maintenance_cycle && decode)));
        ka750_fp_arithmetic unit(.clk(clk),
            .reset(reset || external_enable || end_order || !(fp_selected || (irdx && fp_d_first))),
            .emod_f(maintenance_cycle && ir==8'h54),
            .to_int(fp_to_int),.int_overflow(fp_int_overflow),
            .from_int(fp_from_int),.int_size(ir[1:0]),
            .convert(fp_convert),.divide(WITH_FP_DIV && ir[2:1]==3 && !fp_convert && !fp_from_int),.divzero(fp_divzero),
            .add_sub((WITH_FP_ADD && !ir[2]) || fp_from_int),.subtract(ir[1] || fp_compare),
            .compare(fp_compare),.compare_zero(fp_compare_zero),.precision_d(ir[5]),.high_half(word[39:34]==6'h3d),
            .advance(advance),.commit(commit),.order(word[19:16]),.mbus(mbus),.wbus(wbus),
            .valid(fp_valid),.reserved(fp_reserved),.overflow(fp_overflow),
            .underflow(fp_underflow),.result(fp_result));
    end else begin: no_accelerator
        assign fp_compare_zero=0;
        assign fp_int_overflow=0;
        assign {fp_valid,fp_reserved,fp_divzero,fp_overflow,fp_underflow,fp_result}=37'b0;
    end endgenerate
    // OS.FIDRED sets FLAG0 for the FPA register path. On fallback
    // OS.DRED would leave it clear (CMT098 scans 1119,1127,1129).
    wire fp_d_fallback=address==14'h4f3 && !fp_d_first &&
                       ((fp_inspect && fp_d_op(ir)) || ir[7:1]==7'h3a);
    always @(posedge clk) begin
        if(reset || external_enable || service_vector || trap) but_service <= 0;
        else if(advance) but_service <= commit && decode_cycle && !defer_fetch;
    end
    // DC629 sections 2.1.5–2.1.7, pp.263–264. Sample the old T bit on
    // the first enabled cycle after LD IR unless SAC takes service.
    // A simultaneous PSL write ORs its TP bit with the sampled T.
    wire clear_tp = word[77:76]!=3 && word[75:71]==5'h12;
    wire load_psl = driven && word[30:25]==0;
    always @(posedge clk) begin
        if(reset) begin compatibility_mode<=0; trace_pending<=0; end
        else if(commit) begin
            if(load_psl) compatibility_mode<=wbus[31];
            if(but_service || load_psl || clear_tp)
                trace_pending <= (but_service && psw_controls[0]) || (load_psl && wbus[30]);
        end else if(but_service && active_cycle && !service_vector && !trap)
            // XB and CMI can stall the first order after the IR load.
            // Sampling T must not depend on an immediate bus response.
            trace_pending <= psw_controls[0];
    end
    // EK-KA750-TD-002 fig. 2-59. Probe the TB before issuing
    // a translated data cycle. Keep sampling while the VA is held.
    reg [3:0] tbgdr, tbgpr;
    // WRITE.NOREG is qualified by the saved destination, even
    // while IRD1 is inspecting the following instruction.
    // KA750 TD pp.2-133–134. Modify intent checks write access
    // while retaining the read transfer and BUS<3> trap class.
    // READ.LONG fetches the containing longword. The shifter still
    // needs the original VA byte offset (EK-KA750-TD-002 scan p.195).
    // READ.LONG.MOD and WRITE.LONG also use that aligned address.
    // The latter writes on the same microcycle as the next IRD1.
    // IANDE.MIC p.912 reads the physical SCB vector independently
    // of the current mode, translation state and instruction data size.
    // PRLDSV.MIC p.899. Loading LONLIT leaves the bus field active.
    // P0BR is read while the P0LR validation mask is latched.
    wire read_physical = word[24:20]==0;
    // CONTRL.MIC pp.461–463 explicitly aligns VA before BUS 13.
    // KA750 TD pp.2-134–135. Lock reads require write permission.
    // TD 2.5.2.1 and 2.5.7.1. ADK masks MA, leaving VA intact
    // for a subsequent physical, no-microtrap or TB probe cycle.
    wire [31:0] va_latch;
    wire full_address = word[24:20]==0 || word[24:20]==2 ||
                        word[24:20]==8 || word[24:20]==12 ||
                        word[24:20]==14 || word[24:22]==7;
    assign va=compatibility_mode && !full_address ? {16'b0,va_latch[15:0]} : va_latch;
    wire read_lock = word[24:20]==5'h13;
    wire write_unlock = word[24:20]==5'h1b;
    wire aligned_read = read_physical || word[24:20] == 5'h11 || word[24:20] == 5'h15;
    // EK-KA750-TD-002 pp.2-135,2-137. WRITE.PHY bypasses
    // translation and writes the unrotated PTE in a full CMI beat.
    wire write_physical = word[77:76]!=3 && word[24:20]==8;
    // MM.MIC pp.988–989. After probing the SPTE in kernel mode,
    // WRITE.LONG.NOTRAP updates M in the translated process PTE.
    // DEFIN.MIC BUS=0E suppresses ACV. The preceding probe
    // required read access, even when the SPTE is read-only.
    wire pte_write = word[77:76]!=3 && word[24:20]==5'h0e;
    reg split_active;
    // TD pp.2-134–135. WRITE.SEC and WRITE.UNLOCK.SEC also operate
    // independently of the microtrap handler. WCTRL 2A supplies all
    // lanes unrotated. The earlier write determined how many are valid.
    reg [1:0] write_size;
    always @(posedge clk) begin
        if(reset) write_size<=0;
        else if((commit || trap) && word[24:22]==3'b110) write_size<=dsize;
    end
    wire direct_second=!split_active && word[24:21]==4'b0101;
    wire [3:0] second_lanes=write_size!=2 ? 4'b0001 :
                            va[1:0]==3 ? 4'b0111 : va[1:0]==2 ? 4'b0011 : 4'b0001;
    wire aligned_write = direct_second || word[24:20] == 5'h19 || write_physical || pte_write;
    wire aligned_access = aligned_read || aligned_write;
    wire read_modify = read_lock || word[24:21] == 4'ha;
    wire [4:0] bus_op = aligned_write || write_unlock ? 5'h18 : aligned_read || read_modify ? 5'h10 : word[24:20] == 5'h1a ?
                        (dst_rmode ? 5'b0 : 5'h18) : word[24:20];
    assign probe = but_code==6'h1e && bus_op[4:2]==3'b111;
    // CMT098 pp.975–978 and EK-KA750-TD-002 table 2-1. The
    // unaligned trap saves the failing microaddress. Its handler emits
    // two explicit CMI references, restores VA, then retries without
    // performing the original bus operation a third time.
    reg split_page, split_unlock, suppress_bus;
    reg [31:0] wdr, first_data;
    reg [1:0] saved_size;
    reg [14:0] split_frame;
    wire tb_ready, modified;
    wire access_data = bus_op == 5'h10 || bus_op == 5'h18;
    wire crosses = dsize == 1 ? va[1:0] == 3 : dsize == 2 && va[1:0] != 0;
    // A mapped reference must resolve its translation and permissions
    // before the lower-priority unaligned trap. Crossing a 512-byte
    // page on a write requires a separate probe (MM.MIC p.977).
    // Page-crossing writes issue MM.PB.PROBE before either store.
    // OS.MOD 011E (scan 1103) uses READ.MOD. MM.UA.READ (975)
    // assembles it before the later write probes both pages. Locked
    // writes have dedicated UTR vectors 0024 and 0026.
    wire page_cross = dsize==1 ? &va[8:0] : dsize==2 && &va[8:2] && |va[1:0];
    wire needs_split = !aligned_access && access_data && crosses &&
                       (!split_active || (maintenance_cycle && !suppress_bus)) &&
                       (!mme || !page_cross || !read_lock);
    wire unaligned = needs_split && (!mme || tb_ready) &&
                     recognized && (!stream_op || available);
    // MM.MIC p.975. SET STACK FLAG distinguishes READ.NOTRAP
    // for the first beat from PTE reads during a nested TB miss.
    wire first_ref = split_active && ((bus_op == 2 && word[75:71]==5'h0d) || bus_op == 12);
    wire second_ref = split_active && (bus_op == 6 || bus_op == 10 || bus_op == 11);
    wire split_ref = first_ref || second_ref;
    // READ.SECOND uses VA+4. Resolve its own translation before
    // issuing the second CMI request on a page boundary.
    wire translate_second = split_page && second_ref;
    // MM.GET.PTE uses READ.NOTRAP for both physical system and
    // translated process table entries (CMT098 pp.997–999).
    wire pte_read = bus_op==2 && !first_ref;
    // TD pp.177,195, Tables 2-28/29. READ.NT receives a full
    // aligned beat even for an unaligned VA. READ.SEC enables only
    // the high MDR lanes missed by the first reference. The split
    // microtrap sequence below already saves both beats separately.
    wire read_second = bus_op==6 && !second_ref;
    wire full_beat = pte_read || read_second;
    wire [63:0] rotate_pair = {memory_write_data,memory_write_data};
    wire [31:0] rotated_read = rotate_pair[{1'b0,va[1:0],3'b000} +: 32];
    wire [31:0] keep_first = 32'hffffffff >> {va[1:0],3'b000};
    wire [4:0] port_op = (bus_inhibit || suppress_bus) ? 5'b0 : full_beat ? 5'h10 : split_ref ?
                         (bus_op[3] ? 5'h18 : 5'h10) : bus_op;
    wire [63:0] pair = {memory_write_data,first_data};
    wire [31:0] assembled = pair[{1'b0,va[1:0],3'b0} +: 32];
    wire [31:0] load_data = !suppress_bus ? memory_write_data :
                            saved_size == 1 ? {16'b0,assembled[15:0]} : assembled;
    // A split retry already retains the original MDR while the
    // memory port collects both beats. Keep that source until the
    // combined longword replaces it at retirement.
    assign mdr_source = bus_inhibit && !suppress_bus ? second_mdr : mdr;
    wire [31:0] mdr_input = read_second ? (mdr & keep_first) | (rotated_read & ~keep_first) :
                            pte_read ? rotated_read : load_data;
    // MM.MIC pp.978–980 restores both WDR beats from MM.TEMP4.
    wire [31:0] split_store = word[30:25]==6'h2a ? rbus : wdr;
    wire [63:0] store_pair = {32'b0,split_store} << {va[1:0],3'b0};
    wire [7:0] store_mask = (saved_size == 1 ? 8'h03 : 8'h0f) << va[1:0];
    wire [3:0] port_lanes;
    assign memory_lanes = direct_second && data_write ? second_lanes : split_ref && data_write ?
                          (first_ref ? store_mask[3:0] : store_mask[7:4]) : port_lanes;
    // VFIELD.MIC pp.446–447 dispatches all INSV widths in the store.
    assign unsupported = !service_vector && ((unsupported_memory && !needs_split) ||
                         ((available || !stream_op) && !recognized));
    // RETURN AND SUPPRESS (MM.MIC p.978) reuses the completed beats.
    // A TB refill must not restart the reference if its first tag was evicted.
    wire mapped = mme && !bus_inhibit && !suppress_bus && !read_physical && !write_physical && (translate_second || full_beat || bus_op == 5'h10 || bus_op == 5'h18);
    // Share the synchronous TB lookup. In mapped mode request only
    // the XB word needed for the current decode. An issued CMI read
    // keeps its physical address even if PC or MME changes.
    wire [31:0] candidate;
    wire xb_bus_error, xb_nxm;
    wire fetch_error = stream_op && xb_bus_error;
    wire fetch_needed = mme && stream_op && !available && !xb_bus_error && !prefetch && !data_request;
    // EK-GA750-RM-001 ADK (scan pp.33,36,42). TB GRP n WR
    // checks the latched tag hits before using REPLACE 0. Read the
    // synchronous tags first, including on a PTE modified-bit refill.
    wire load_tb = word[30:25]==6'h28;
    // ECKAC 025 line 6247 uses BUS 07, 027 uses 1F. Both read through
    // the M mux, using the same registered tag lookup as a translation.
    wire read_tb = ms==5'h1f && (bus_op==5'h07 || bus_op==5'h1f) && word[77:76]!=3;
    wire lookup_data = ((mme && (probe || mapped)) || load_tb || read_tb) && (!stream_op || available);
    wire [3:0] protection;
    // EK-GA750-RM-001 ACV table 3. Reserved code 1 fails closed.
    function automatic readable(input [3:0] prot, input [1:0] mode);
        case(mode)
            0: readable = prot>=2;
            1: readable = prot>=4;
            2: readable = prot==4 || prot>=8;
            3: readable = prot==4 || prot>=12;
        endcase
    endfunction
    wire [1:0] hits, tag_fault;
    wire [2:0] data_fault;
    wire [23:0] physical;
    wire tb_write = commit && driven && load_tb;
    wire group = replace_group;
    wire [1:0] write_groups = hits | ({group,!group} & ~{hits[0],hits[1]});
    wire [1:0] update = clear_tb ? 2'b11 : tb_write ? write_groups : 2'b00;
    wire [3:0] group_faults = {tag_fault, hits & {2{|data_fault}}};
    function automatic writable(input [3:0] prot, input [1:0] mode);
        case(mode)
            0: writable = prot>=2 && prot[1:0]!=3;
            1: writable = prot==4 || prot==5 || prot==8 || prot==9 || prot==12 || prot==13;
            2: writable = prot==4 || prot==8 || prot==12;
            3: writable = prot==4;
        endcase
    endfunction
    wire fetch_result = fetch_needed && tb_ready;
    wire hit = |hits;
    wire need_write = !fetch_needed && (bus_op==5'h18 || (translate_second && bus_op[3]) || (probe && !bus_op[1]) || read_modify);
    // MM.PRB.WRITE1 (p.1006) checks the target stack in the requested
    // mode before CHMx changes PSL. BUS 1C and 1E take mode from WBUS.
    wire [1:0] access_mode = !fetch_needed && (pte_write || pte_read) ? 2'b0 :
                             !fetch_needed && probe && !bus_op[0] ? wbus[25:24] : current_mode;
    wire allowed = need_write ? writable(protection,access_mode) : readable(protection,access_mode);
    wire fetch_bad = fetch_result && ((|group_faults) || &hits);
    wire fetch_miss = fetch_result && !hit;
    wire fetch_denied = fetch_result && hit && !allowed;
    assign target_fault = fetch_miss || fetch_denied;
    wire fetch_ok = fetch_result && hit && allowed && !fetch_bad;
    ka750_tb_store translations(.clk(clk), .advance(advance || reset || external_enable), .lookup(run && !parity_error &&
        ((lookup_data && !commit && !trap) || (fetch_needed && !tb_ready))),
        .force_parity((load_tb || mapped || fetch_needed) && word[75:71] == 5'h1e), .disabled(tbgdr[1:0]),
        .address(clear_tb ? tb_address : fetch_needed ? candidate : va), .update(update),
        // TD p.225 and ECKAC 04E lines 6609–6610. WCTRL 29
        // selects both banks. WB08 supplies VALID even for a clear.
        .rotated_pte(wbus[23:0]), .ready(tb_ready),
        .hits(hits), .physical(physical), .modified(modified), .protection(protection),
        .tag_fault(tag_fault), .data_fault(data_fault));
    wire check_translation = run && !parity_error && lookup_data && mapped && tb_ready;
    always @(posedge clk) begin
        if (reset || processor_init) begin
            mme <= 0;
            tbgdr <= 0;
            tbgpr <= 0;
            replace_group <= 0;
        end else begin
            // GA750 ADK scan 36, TD fig. 2-4, ECKAC 030 lines
            // 8189-8222. REPLACE toggles each half-cycle unless forced.
            // A full clock preserves phase. CLKX adds one half-cycle.
            // A blocked instruction-stream refill adds a half cycle.
            // Count each accepted beat once, not FPGA wait clocks or
            // speculative fills. ECKAL lines 5431-5440 exercise both banks.
            if (tbgdr[3]) replace_group <= tbgdr[2];
            else if ((order_complete && word[15]) ||
                     (stream_op && !available && prefetch && memory_ready))
                replace_group <= !replace_group;
            if (memscr_write && memscar == 0) mme <= wbus[24];
            if (memscr_write && memscar == 3) tbgdr <= wbus[27:24];
            if (check_translation || (trap && fetch_bad)) tbgpr <= tbgpr | group_faults;
            else if (memscr_write && memscar == 13) tbgpr <= wbus[27:24];
        end
    end
    reg tb_error;
    always @(posedge clk) begin
        if (reset || processor_init) tb_error <= 0;
        else if ((check_translation && (|group_faults || &hits)) || (trap && fetch_bad)) tb_error <= 1;
        else if (memscr_write && memscar == 8) tb_error <= wbus[26];
    end

    // DC628 request 5. CML cache parity reports on the following
    // order even if it does not source MDR (ECKAC 5272-5276).
    // NXM remains deferred until MDR selection.
    // A trap substitutes a vector fetch for the entire microinstruction.
    // KA750 pp.33,214,227,229. CMI no-response latches BER<3>.
    // MCESR bit 3 clears BER, independently of the TB parity summary.
    reg nxm;
    wire [22:1] requests;
    wire inhibit;
`ifdef KA750_RDM
    assign probe_gen_dest_l = !inhibit;
`endif
    // With mapping off no TB lookup is required. Keep the unaligned
    // request below parity and deferred bus errors in DC628 priority.
    ka750_trap_requests traps(.bus_enable(check_translation || unaligned), .writing(word[23]), .check_tb(mme),
        .modified(modified), .hits(unaligned && !mme ? 2'b01 : hits), .bad_translation(check_translation && |group_faults), .access_fault(check_translation && hit && !allowed && !pte_write && !pte_read),
        .bus_error(lock_expired || cache_check || (mdr_fault && ms == 5'h12 && word[77:76] != 3)),
        .unaligned_ub(1'b0), .exception(parity_error ? 3'd7 : fp_fault ? 3'd6 : unaligned ? (write_unlock ? (mme && page_cross ? 3'd3 : 3'd5) :
            mme && page_cross && bus_op==5'h18 ? 3'd2 : 3'd1) : 3'd0), .select_xb(ms==5'h17), .xb_active({fetch_error,fetch_result}),
        .xb_bad_translation({1'b0,fetch_bad}), .xb_bus_error({fetch_error,1'b0}), .xb_unaligned(2'b0),
        .xb_missing({1'b0,fetch_miss}), .xb_denied({1'b0,fetch_denied}), .tb_miss(), .requests(requests));
    ka750_trap_priority priority_logic(.requests(requests), .number(),
        .microvector(vector_bits), .inhibit(inhibit));
    // TD Table 2-27 and WCTRL 2A/2E. Rotate all four byte lanes
    // into WDR. The CMI byte mask applies only to the later write.
    wire [63:0] wdr_pair = {wbus,wbus};
    always @(posedge clk) begin
        if (trap && (vector_bits == 1 || (vector_bits >= 4 && vector_bits <= 7)))
            wdr <= wbus;
        else if (commit && word[30:25]==6'h2a)
            wdr <= wbus;
        else if (commit && word[30:25]==6'h2e)
            wdr <= wdr_pair[{1'b0,2'b00-va[1:0],3'b000} +: 32];
    end
    // BUT XB trap requests 19..22 are outside the data inhibit group.
    assign trap = run && (inhibit || |requests[22:19]);
    always @(posedge clk) begin
        // A denied MM.PB.PROBE leaves via the ACV path without
        // RETURN AND SUPPRESS. Drop abandoned split state on a new
        // macroinstruction as well (e.g. a TNV handler entry).
        if (reset || external_enable || processor_init ||
            (commit && (native || (clear_tp && word[30:25]==4) ||
                        (split_page && probe && hit && !allowed)))) begin
            split_active <= 0;
            split_page <= 0;
            split_unlock <= 0;
            suppress_bus <= 0;
        end else if (trap && (vector_bits == 1 || (vector_bits >= 4 && vector_bits <= 7))) begin
            split_active <= 1;
            split_page <= mme && page_cross;
            split_unlock <= write_unlock;
            saved_size <= dsize;
            split_frame <= physical[23:9];
        end else if (commit && split_active) begin
            if (first_ref && bus_op == 2) first_data <= memory_write_data;
            if (but_code == 2 && word[75:71] == 5'h1b) suppress_bus <= 1;
            else if (suppress_bus) begin
                split_active <= 0;
                suppress_bus <= 0;
            end
        end
    end
    // KA750 TD pp.191,197,205 and IANDE.MIC pp.937–938. Stall
    // the grant microinstruction during CMI address and data phases.
    // The granted source supplies the full SCB offset (MBA or UBI).
    reg [1:0] grant_phase;
    wire lock_timeout,port_timeout;
    // TD 2-134, 2-151, 2-154. While a READ LOCK awaits CMI,
    // independent microorders can still retire. DC623 section 2.3
    // clocks its 8-bit counter on alternate B clocks. ECKAC4 6366–6375,
    // 6510–6513 identify the 8-bit CMK counter in M clocks.
    reg [7:0] lock_age;
    assign lock_expired=lock_waiting && lock_blocked && &lock_age;
    wire post_lock=maintenance_cycle && lock_blocked && !lock_waiting;
    assign lock_timeout=(port_timeout && !lock_waiting) || (active_cycle && lock_expired);
    always @(posedge clk) begin
        lock_return<=lock_waiting && data_response && !lock_timeout;
        if(reset || processor_init || lock_timeout || (lock_waiting && data_response)) begin
            if(reset || processor_init) lock_return<=0;
            lock_waiting<=0;
            lock_age<=0;
        end else if(commit && post_lock)
            lock_waiting<=1;
        else if(lock_waiting && active_cycle) lock_age<=lock_age+1'b1;
    end
    // KA750 TD fig. 2-67 and IPR 17<12>. A CMI master can
    // return the data after the CPU has issued the grant.
    wire vector_cycle=WITH_MAINT && rdm_vector;
    reg vector_written;
    wire granting = bus_op==5'h0f;
    wire grant_wait = granting && grant_phase!=2;
    assign br5_grant = commit && granting && |br5_vector;
    always @(posedge clk) begin
        if(reset || external_enable || processor_init) begin
            grant_phase <= 0;
            vector_written <= 0;
        end else begin
            if(run && grant_wait) grant_phase <= grant_phase+1'b1;
            else if(commit) grant_phase <= 0;
            if(lock_timeout || vector_cycle) vector_written <= 1;
            else if(commit && granting) vector_written <= |br5_vector;
            else if(memscr_write && memscar==2) vector_written <= wbus[24];
        end
    end
    wire execute_enable = run && !grant_wait && recognized && !inhibit &&
                          (!lookup_data || tb_ready) && (!stream_op || available);
    assign force_parity = word[75:71] == 5'h1f;
    assign caer_write = memscr_write && memscar == 4;
    // DC ADK saved mode, EK-GA750-RM-001 p.37, KA750 TD fig.2-61.
    // Bit 3 samples BUS<2:1> only for operand reads with BUS<4>.
    // READ.NOTRAP during a page walk must preserve the original intent
    // for IE.READ.TNV (CMT098 pp.945–946), even on a translation miss.
    reg [3:0] saved_mode;
    always @(posedge clk) begin
        if (reset || processor_init) saved_mode <= 0;
        else if (memscr_write && memscar == 1) saved_mode <= wbus[27:24];
        // DC626 p.33, TD Table 2-1. BUS CYC DEC is still active
        // after port ready releases request. An ACV trap suppresses
        // D CLK ENABLE for bits 2:0. Bit 3 has a separate read gate.
        else begin
            if (commit && !bus_inhibit && (port_op==5'h10 || port_op==5'h18 || probe))
                saved_mode[2:0] <= {!mme || read_physical || write_physical,access_mode};
            if ((commit || (trap && check_translation && !fetch_needed)) &&
                bus_op==5'h10 && word[24] && !bus_inhibit)
                saved_mode[3] <= ~|word[22:21];
        end
    end
    // EK-KA750-TD-002 Figs. 2-59 through 2-61. CAK stores
    // the full control nibble (ECKAC 002), but only bit 0
    // disables cache hits. UTR supplies the low MCESR bits.
    reg [2:0] cache_control_high;
    reg [1:0] mcesr_low;
    reg last_tb_hit;
    always @(posedge clk) begin
        if (reset || processor_init) begin
            cache_control_high <= 0;
            mcesr_low <= 0;
            last_tb_hit <= 0;
        end else begin
            if (memscr_write && memscar == 6) cache_control_high <= wbus[27:25];
            if (trap && (fetch_error || fetch_bad)) mcesr_low[0] <= 1;
            else if (data_response && memory_fault) mcesr_low[0] <= 0;
            else if (memscr_write && memscar == 8) mcesr_low <= wbus[25:24];
            if (check_translation || fetch_result) last_tb_hit <= hit;
        end
    end
    wire [31:0] selected_scr = memscar == 1 ? {4'b0,saved_mode,24'b0} :
        memscar == 2 ? {7'b0,vector_written,24'b0} :
        memscar == 4 ? {4'b0,caer,24'b0} :
        memscar == 9 ? {4'b0,nxm,uncorrectable,lost_error,crd_seen | memscr[24],memscr[23:0]} :
        memscar == 8 ? {4'b0,bus_error,tb_error,mcesr_low,24'b0} :
        memscar == 6 ? {4'b0,cache_control_high,cache_disabled,24'b0} :
        memscar == 12 ? {7'b0,last_tb_hit,24'b0} :
        memscar == 14 ? {7'b0,cache_write_only,24'b0} :
        memscar == 13 ? {4'b0,tbgpr,24'b0} :
        memscar == 3 ? {4'b0,tbgdr,24'b0} :
        memscar == 0 ? {7'b0,mme,24'b0} : memscr;
    // Count physical time even while CPU speed is throttled. A blocked
    // request must never reach a slave, including on the timeout edge.
    ka750_cmi_lock #(.CLOCKS_PER_US(CLOCKS_PER_US)) locks(
        .clk(clk), .reset(reset || processor_init),
        .peer_request(WITH_CMI_PEER && peer_lock_request),
        // DC623 LOCK SET K input includes TIMEOUT as well as WRITE UNLOCK.
        .peer_release(lock_timeout || (WITH_CMI_PEER && peer_unlock)), .peer_granted(peer_lock_granted),
        .read_lock(memory_read_lock), .write_unlock(memory_write_unlock),
        .completed(data_request && !prefetch && (memory_ready || memory_fault)),
        .failed(memory_fault), .blocked(lock_blocked), .timeout(port_timeout));
    wire data_done = lock_timeout || (!lock_blocked && (memory_ready || memory_fault));
    wire write_error=memory_request && memory_write && memory_fault;
    always @(posedge clk) begin
        if(reset || processor_init) we_pending<=0;
        else if(write_error) we_pending<=1;
        else if(we_vector || (vector_ack && irq_code==3'd6)) we_pending<=0;
    end
    assign data_response = data_request && !prefetch && !data_write && data_done;
    always @(posedge clk) begin
        if (reset || processor_init) begin
            crd_seen <= 0;
            response_fault <= 0;
            response_parity <= 0;
            cache_check <= 0;
            uncorrectable <= 0;
            lost_error <= 0;
            mdr_fault <= 0;
            bus_error <= 0;
            nxm <= 0;
        end else begin
            if(corrected_response) crd_seen<=1;
            else if(memscr_write && memscar==8 && !wbus[27]) crd_seen<=0;
            if (data_response) response_parity <= memory_fault && !memory_nxm && !lock_timeout;
            if (trap) cache_check <= 0;
            else if (commit && (bus_op == 5'h10 || full_beat)) cache_check <= response_parity;
            // TD Fig. 2-61. Count completed responses, not wait cycles.
            // TD p.229. A parity response is recorded at prefetch
            // completion. DC628 reports the buffered status again
            // when the operand references the failed XB (ECKAC 05F/060).
            if (((data_response || write_error) && memory_fault && !memory_nxm && !lock_timeout) ||
                (prefetch && memory_fault && !memory_nxm) ||
                (trap && fetch_error && !xb_nxm)) begin
                uncorrectable <= 1;
                if (uncorrectable || nxm || crd_seen) lost_error <= 1;
            end else if(corrected_response) begin
                if (uncorrectable || nxm || crd_seen) lost_error<=1;
            end else if (memscr_write && memscar == 8 && !wbus[27]) begin
                uncorrectable <= 0;
                lost_error <= 0;
            end
            if (data_response) response_fault <= lock_timeout || memory_fault || (second_ref && response_fault);
            if (lock_return || (commit && !post_lock && (bus_op == 5'h10 || full_beat))) mdr_fault <= response_fault;
            else if (trap || (commit && (word[30:25] == 6'h27 || word[30:25] == 6'h2b ||
                     word[30:25] == 6'h2f || (word[30:25] == 6'h23 && driven)))) mdr_fault <= 0;
            if (lock_timeout || ((data_response || write_error) && memory_nxm) || (trap && fetch_error && xb_nxm)) nxm <= 1;
            else if (memscr_write && memscar == 8 && !wbus[27]) nxm <= 0;
            if (write_error || corrected_response || lock_timeout || (data_response && memory_fault) || (trap && fetch_error)) bus_error <= 1;
            else if (memscr_write && memscar == 8) bus_error <= wbus[27];
        end
    end
    // Never preempt an issued request. A data cycle in the current
    // microword takes priority over starting a speculative fetch.
    assign memory_request = prefetch || (data_request && !lock_blocked);
    assign memory_write = !prefetch && data_write;
    assign memory_read_lock = !prefetch && data_request && (read_lock || lock_waiting);
    assign memory_write_unlock = !prefetch && data_request && (write_unlock || (direct_second && word[20]) || (second_ref && split_unlock));
    reg [23:0] fetch_pa;
    // MM.GET.PTE temporarily clears MME for the SPTE read. Do not
    // prefetch the faulting virtual PC as a physical address while
    // the miss handler owns the buffer. FLUSH XB restarts fetching.
    // A probe can enter MM.GET.PTE without taking a microtrap.
    // Suspend speculative physical fetches across a mapping change
    // until the PC is reloaded or an instruction byte is demanded.
    reg mapping_changed;
    always @(posedge clk) begin
        if(reset || processor_init || load_pc) mapping_changed <= 0;
        else if(memscr_write && memscar == 0 && mme != wbus[24])
            mapping_changed <= !wbus[24];
    end
    wire physical_fetch = !mme && (!mapping_changed || stream_op);
    reg xb_fault, previous_dest_inh_l;
    // ECKAB4 5978–5982, 6068, 6109. BUTXB gates PREV DEST INH L
    // onto CS ADDR 0. Capture GEN DEST INH L on M clocks only,
    // including a trapping clock that suppresses normal retirement.
    always @(posedge clk)
        if(reset) previous_dest_inh_l<=1;
        else if(order_complete || trap || service_vector) previous_dest_inh_l<=!inhibit;
    always @(posedge clk) begin
        if(reset || load_pc) xb_fault <= 0;
        else if(trap && (fetch_result || fetch_error || check_translation)) xb_fault <= 1;
    end
    reg translated_fetch;
    always @(posedge clk) begin
        if(reset) translated_fetch <= 0;
        else if(!prefetch) begin
            translated_fetch <= fetch_ok;
            if(fetch_ok) fetch_pa <= physical;
        end
    end
    // TD p.175. The PC remains 32 bits. Only MAD<23:02> drives
    // PAD for an untranslated instruction fetch.
    assign memory_address = prefetch ? {8'b0,translated_fetch ? fetch_pa : fetch_address[23:0]} : data_address;
    ka750_xb xb(.clk(clk), .reset(reset), .load_pc(load_pc), .new_pc(relative_pc ? pc + wbus : wbus),
        .consume(order_complete && consume_stream), .bytes(bytes), .pc(pc),
        .candidate(candidate), .permit(run && !xb_fault && (fetch_ok || physical_fetch) && !inhibit && !data_request && ((!word[24] && !split_ref) || (stream_op && !available))),
        .stream(stream), .available(available), .request(prefetch),
        .location(fetch_address), .ready(memory_ready), .fault(memory_fault), .nxm(memory_nxm),
        .bus_error(xb_bus_error), .no_response(xb_nxm), .read_data(memory_read_data));
    // IRDx entries without a load leave the operand latches alone.
    // KA750 TD table 2-8: CM always sources OSR from XBUF<7:0>.
    // The six-bit PDP-11 specifier feeds the CM branch logic only.
    wire [15:0] decode_stream=cm_decode ?
        (decode_cycle ? {stream[7:0],cm_opcode} : cm_instruction) : stream[15:0];
    ka750_operand operands(.clk(clk), .reset(reset), .commit(order_complete && !defer_fetch && (!irdx || destination_load)),
        .but_code(but_code), .stream(decode_stream), .disable_osr(disable_osr), .ir(ir), .osr(osr),
        .count(ird_count), .size(operand_size), .size_known(size_known), .offset(mode_offset));
    // TD 2.5.7.1: WRITE.LONG uses the latched WDR when the same
    // order uses WBUS to replace VA. The request captures the old VA.
    wire store_from_wdr=word[24:20]==5'h19 && word[30:25]==6'h25;
    // The port holds the original address until the peer releases or
    // the timer expires. A second transfer and MDR consumers must wait.
    wire port_retire;
    assign retire=port_retire || (execute_enable && post_lock);
    ka750_memory_port memory(
        .posted(lock_waiting), .compat(cm_decode),
        .clk(clk), .reset(reset || (lock_waiting && processor_init)),
        .execute(execute_enable && !lock_return && !(lock_waiting && ms==5'h12)),
        .bus_op(port_op), .wctrl(split_ref || aligned_write || write_unlock ? 6'h2e : word[30:25]), .size(split_ref || aligned_access || full_beat ? 2'd2 : dsize),
        // The parity diagnostic issues WRITE with ALPCTL/NOP. Model
        // its unspecified payload as zero only for a local forced write.
        .va(split_ref ? (mme ? {8'b0,translate_second ? physical[23:9] : split_frame,va[8:2],2'b0} : {va[31:2],2'b0}) :
            mapped ? {8'b0,physical[23:9],va[8:2],(aligned_access || full_beat) ? 2'b0 : va[1:0]} :
            (aligned_access || full_beat) ? {va[31:2],2'b0} : va),
        .wbus(split_ref ? (first_ref ? store_pair[31:0] : store_pair[63:32]) : (store_from_wdr || (direct_second && word[30:25]!=6'h2a)) ? wdr : wbus),
        .lanes(port_lanes), .driven(split_ref || direct_second || store_from_wdr || driven || (cache_write_only && force_parity && word[57:48] == 10'h364)),
        .retire(port_retire),
        .unsupported(unsupported_memory), .request(data_request), .writing(data_write),
        .location(data_address), .read_data(memory_read_data),
        .write_data(memory_write_data), .ready(data_done && !prefetch));

    // FPS1 uses the action selector in START<1:0> and the independent
    // HALT input on branch bit 2 (CMT098 DEFIN.MIC, BUT note 10).
    // CMT098 pp.79,510–511,873. On a physical probe PA asserts
    // UVCTR bits 3,1,0 (EK-KA750-TD-002 p.2-135). Bit 2 is masked
    // by the branch base at TBCK. Mapped probes require access checks.
    wire [1:0] rbs_status, rei_check;
    // SPA drives only WBUS<3:0> (DC616 2.3.13). Preserve the
    // unconnected high lines during maintenance bus captures.
    reg [3:0] rnum;
    wire read_rnum=maintenance_cycle && word[77:76]!=3 && ms==5'h16;
    wire rbs_output = word[77:76]!=3 && (ms==5'h1c || ms==5'h1e);
    // KA750 TD pp.2-135/136. PTE check samples the rotated WBUS
    // image. A probe samples the stored translation without trapping.
    wire pte_access = bus_op==5'h12 ? writable(wbus[7:4],current_mode) :
                      readable(wbus[7:4],bus_op==5'h17 ? 2'b0 : current_mode);
    assign pte_branch = but_code == 6'h1e && (bus_op[4:1]==4'hb || bus_op==5'h12);
    wire pte_valid = pte_access && wbus[8];
    wire [3:0] probe_status = {hit && allowed && !page_cross,modified && hit && allowed,hit,hit && allowed};
    // MPRCHM pp.856,858–859. IPR CHECK selects the stack group
    // for 0..4. SELECT.IPR20 then checks IS to distinguish live SP
    // from saved KSP/ISP. Its second use dispatches the actual write.
    wire stack_ipr = but_code==6'h2e && ms==5'h1d && (mfpr || mtpr) && wbus<=4;
    // TD pp.246-247, SPASTA sources for branch on scratchpad status.
    wire [1:0] spa_status=rbs_output ? rbs_status :
        ms==5'h1d ? (wbus[3:0]<=4 ? 2'd3 : wbus[3:0]<8 || wbus[3:0]>=14 ? 2'd2 : 2'd0) :
        rnum==14 ? 2'd1 : rnum==7 ? 2'd2 : rnum==6 ? 2'd3 : 2'd0;
    reg [1:0] alu_state;
    wire [1:0] ccbr, srk_status;
    // DPM19 E31 odd-address check and DPM16 E66 compound branches.
    // BUT 21 can coincide with loading VA. Check the address being
    // formed this cycle, before the VA latch changes (CM word abort 6).
    // The CM extension word advances PC by two, retaining bit zero.
    wire cm_odd = word[30:25]==6'h20 ? pc[0] ^ wbus[0] :
                  word[30:25]==6'h25 ? wbus[0] : va[0];
    assign branch_mask = cm_decode && but_code==6'h21 ? {13'b0,cm_odd && !cm_byte} :
                         cm_decode && but_code==6'h18 ? {10'b0,cm_offset} :
                         maintenance_cycle && but_code==6'h36 ? {12'b0,ccbr[0],srk_status[0]} :
                         maintenance_cycle && but_code==6'h37 ? {12'b0,srk_status} :
                         maintenance_cycle && but_code==6'h35 ? {11'b0,ccbr,!ir[0]} :
                         (maintenance_cycle || cm_decode) && but_code==6'h2e ? {12'b0,spa_status} : stack_ipr ? 14'd3 : but_code==6'h2e && rbs_output ? {12'b0,rbs_status} :
                         select_ipr ? {12'b0,current_mode} :
                         // IANDE.MIC p.967. DC630 validates the proposed PSL.
                         but_code==6'h1e && word[30:25]==6'h37 ? {12'b0,rei_check} :
                         micro_vector ? {11'b0,irq_code} :
                         mode_vector ? {11'b0,interrupt_stack,current_mode} :
                         but_code == 6'h0f ? {13'b0,fpd} :
                         but_code == 6'h20 ? {13'b0,previous_dest_inh_l} :
                         pte_branch ? {11'b0,pte_valid && wbus[3],pte_valid,pte_access} :
                         but_code == 6'h1e && probe ? (mme ? {10'b0,probe_status} : 14'hf) :
                         maintenance_cycle && but_code==6'h2d && word[32:25]!=8'hc7 && word[30:25]!=6'h2f ? {12'b0,ccbr} :
                         but_code == 6'h2d && (word[30:25] == 6'h2f || word[32:25]==8'hc7) ? {13'b0,(maintenance_cycle || cm_decode) ? branch_pin : branch_taken} :
                         operand || but_code == 6'h18 ? {10'b0,cm_decode ? cm_offset : mode_offset} :
                         but_code == 6'h23 ? {13'b0,ir[5]} :
                         but_code == 6'h22 ? {13'b0,ir[2]} :
                         but_code == 6'h19 ? {11'b0,instr_reg[2:0]} :
                         // CMT098 pp.470-471. Compare the limit against
                         // the updated index, distinguishing equality by IR0.
                         but_code == 6'h24 ? {13'b0,dst_rmode} :
                         but_code == 6'h2f ? {13'b0,trace_pending} :
                         // MP01024 DPM16 E57/E52/E43. CCBR1
                         // inhibits the interrupt term on bit zero.
                         maintenance_cycle && but_code==6'h2c ? {12'b0,ccbr[1],!ccbr[1] && (irq_pending || timer_service)} :
                         but_code == 6'h35 && aob ? {11'b0,$signed(aob_limit)<$signed(aob_index),
                                                     aob_limit==aob_index,!ir[0]} :
                         // CMT098 pp.472-473. Compare the signed index
                         // to one before decrement, then test for wrap.
                         but_code == 6'h35 && sob ? {11'b0,sob_index[31] || sob_index==0,sob_index==1,!ir[0]} :
                         // ECKAB 4298, TD Fig. 2-111. The same TOK
                         // service line feeds the branch and trap encoders.
                         // ECKAB C0, lines 1380-1426. Only branch with
                         // an outstanding request and MMNOINT clear.
                         but_code == 6'h0b ? {12'b0,flow_mask[1] && (timer_service || irq_pending),1'b0} :
                         but_code == 6'h2b ? {flow_mask[13:2],!irq_pending,timer_service} :
                         // ECKAB 1092 BR.SC-4.INT-TS, DECIMAL.MIC p.789.
                         // Final widths 0..3 are independent of service.
                         // Middle groups select 4 (read) or 5 (arbitrate).
                         but_code == 6'h0d ? flow_mask | {13'b0,flow_mask[2] && (timer_service || irq_pending)} :
                         but_code == 6'h31 ? {12'b0,cm_decode ? register_size : operand_size} :
                         // FPS2 BOOT<1:0> selects D,C,B,A in ascending order.
                         but_code == 6'h33 ? {12'b0,boot_device} :
                         but_code == 6'h34 ?
                         {11'b0, !(panel_halt || console_halt), panel_action} :
                         but_code == 6'h32 ? {12'b0,aclo,panel_locked} : flow_mask;

    // TEMP0..7 are common to M and R. TEMP8..15 are separate.
    // M uses locations 0..15. R8..47 occupy 16..55.
    reg [31:0] scratch [0:55];
    // Define FPGA power-up contents for the register save before MV.
    // Unknown bits would also poison the parity of the saved cache lines.
    // No reset write port: subsequent resets must preserve the registers.
    integer slot;
    initial for (slot=0;slot<56;slot=slot+1) scratch[slot]=32'b0;
    wire [5:0] rs = word[77:76] == 1 || word[77:76] == 3 ? 6'd7 : word[39:34];
    // KA750 TD table 2-37. R OR 1 and R+1 differ for odd registers.
    wire [3:0] indexed_number=rs[2] ? rnum+4'd1 : rnum|4'd1;
    wire [1:0] indexed_bank=rs[1:0]==3 ? 2'd1 : rs[1:0];
    wire [5:0] r_addr = (maintenance_cycle || cm_decode) && rs[5:3]==7 ? {indexed_bank,indexed_number} :
                        rs == 6'h30 ? {2'b0,rnum} :
                        (rs == 6'h33 || rs == 6'h31) ? {2'b01,rnum} :
                        (rs == 6'h3f || (quad && rs==6'h3d)) ? {2'b01,rnum+4'd1} :
                        rs == 6'h32 ? {2'b10,rnum} : rs;
    // SPA §2.4.2.1 (EK-GA750-RM-001 p.310) records the RAM-R
    // address. Implicit stack pushes select SP even when RNUM still
    // contains an earlier operand's specifier.
    wire [3:0] rbs_data, rbs_register;
    // The completed store retires the old instruction's backup
    // entries even when the next opcode still needs translation.
    // A branch can also push in an earlier cycle (BSBW at 076F).
    // A fault at the new opcode belongs to the next instruction.
    wire opcode_fault = trap && (fetch_result || fetch_error) && native;
    ka750_rbs backup(.clk(clk), .reset(reset), .commit(commit || opcode_fault), .fetch(decode_cycle),
        .clear_pointer(rs==6'h37), .ms(word[77:76]==3 ? 5'b0 : ms),
        .rnum(r_addr[3:0]), .size(register_size), .status(rbs_status), .value(rbs_data),
        .restored_register(rbs_register));
    wire [5:0] r_index = r_addr < 8 ? r_addr : r_addr < 48 ? r_addr + 6'd8 : 6'd0;
    wire [5:0] m_index = ms < 16 ? {1'b0,ms} : ms == 16 ? {2'b0,rnum} :
                         ms == 17 ? {2'b0,rnum+4'd1} : 6'd0; // TEMP.R+1, DECIMAL.MIC p.727
    // CHAR.MIC pp.545,554–555. Save the instruction address before
    // the string loop borrows PC for fetching source bytes.
    reg [31:0] pcback;
    always @(posedge clk) begin
        if(reset) begin pcback <= 0; fpd <= 0; end
        // KA750 TD scan p.173. IRD1 captures PC+2 even when the XB
        // translation traps before the opcode can be dispatched.
        else if(opcode_fault || (service_vector && trace_fetch) || (trap && but_code==5)) pcback <= pc + 32'd2;
        else if(commit) begin
            // IANDE.MIC subtracts two from PCBACK for the restart PC.
            // IRD1TST also clocks the latch without dispatching an
            // instruction (ECKAC 1669-1684).
            if(native || but_code==5) pcback <= pc + 32'd2;
            // PSL_WB restores first-part-done on REI and clears it
            // when loading the handler PSL (IANDE.MIC pp.915,969).
            if(driven && word[30:25]==0) fpd <= wbus[27];
            if(word[77:76]!=3 && word[75:71]==5'h1d) fpd <= 1;
            if(word[77:76]!=3 && word[75:71]==5'h1c) fpd <= 0;
        end
    end
    // EK-KA750-TD-002 §§2.5.2.1 and 2.5.2.2, table 2-23.
    // The ADD memory-address latch is transparent outside a reference
    // or microtrap. MM.PRB.WRITE.SIZ (CMT098 p.1001) reads MA after
    // restoring VA, with the data address selected and no bus cycle.
    // TD fig. 2-50 and ECKAC 025 mask 00FFFFF8. Read back the
    // rotated PTE fields here. Normal translation uses VA for the offset.
    assign mbus = read_tb ? {8'hff,physical[23:9],hit,protection,modified,3'b0} :
                        ms == 5'h16 && (ediv || emod) ? {28'b0,rnum} : ms == 5'h12 ? mdr_source : ms == 5'h13 ? wdr : ms == 5'h17 ? stream :
                        ms == 5'h19 ? pcback : ms == 5'h1a ? pc :
                        (ms == 5'h18 || ms == 5'h1b) ? va : scratch[m_index];
    // TD scan 239, FLOAT.MIC p.271. R[ZERO] must also drive zero
    // into the borrow logic when CMPD compares against zero.
    assign rbus = rs==6'h36 ? 32'b0 : scratch[r_index];
    assign scbb = scratch[14];
    assign fpd_offset = scratch[12];
    always @(posedge clk) begin
        if (commit && !bus_inhibit && ms==5'h12 && port_op==5'h10)
            second_mdr <= mdr;
        if (lock_return) mdr <= memory_write_data;
        else if (vector_cycle) mdr <= rdm_data;
        else if (br5_grant) mdr <= {22'b0,br5_vector};
        else if (commit && word[30:25] == 6'h27) mdr <= 0;
        else if (commit && word[30:25] == 6'h2b) mdr <= {24'b0,instr_reg};
        else if (commit && word[30:25] == 6'h2f) mdr <= {24'b0,osr};
        // CMT098 0496/04DD save the previous MDR in Q on the same
        // edge that retires the pointer read. Publish data and fault together.
        else if (commit && !post_lock && (!bus_inhibit || suppress_bus) && (bus_op == 5'h10 || full_beat)) mdr <= mdr_input;
        else if (commit && driven && word[30:25] == 6'h23) mdr <= wbus;
        if (reset) rnum <= 0;
        else if (order_complete && decode) rnum <= cm_decode ? {1'b0,cm_specifier[2:0]} : stream[11:8];
        else if (commit && rbs_output && ms==5'h1c) rnum <= rbs_register;
        else if (order_complete && operand) rnum <= cm_decode ? {1'b0,cm_specifier[2:0]} : stream[3:0];
        else if (commit && driven && ms == 5'h1d) rnum <= wbus[3:0];
        // OS.FIDRED-REG (p.1129) presents the low longword from
        // TEMP0 on MBUS while loading MDR with the high longword.
        // If the second mode needs the CPU path, preserve that low
        // word in TEMP1 as OS.DRED-REG would have done (p.1121).
        if (commit && fp_d_fallback)
            scratch[1] <= mbus;
        else if (commit && driven && word[70:69] == 3)
            scratch[m_index] <= wbus;
        // CMT098 p.221 BIC3 saves a sized intermediate in R[TEMP1]
        // even for a memory destination. OS.WRT1 follows immediately.
        // DEFIN.MIC DST.R and DST.R+1 inhibit scratchpad writes
        // for memory destinations, including longword ASHL results.
        else if (commit && driven && !((rs==6'h31 || rs==6'h3d) && !dst_rmode) &&
                 (word[70:69] == 2 ||
                 (word[70:69]==1 && word[30:25]==6'h1c && rs<48) ||
                 // CHAR.MIC pp.602,609–610,613,622. Pack the low word of the
                 // length difference in R2 and sign-extend via TEMP2.
                 (word[70:69]==1 && fpd && dsize==1 && ((rs==18 && (ms==1 || ms==2 || ms==10)) || (rs==2 && ms==10))) ||
                 // EDIT.MIC 34011. Preserve the leading zero count in R0<31:16>.
                 (word[70:69]==1 && rs==16 && editpc && dsize==1) ||
                 // EDIT.MIC 33782. LOAD FILL replaces only the low byte of R2.
                 // FLOAT.MIC pp.381,395. Decrement the degree without altering the restart PC delta.
                 (word[70:69]==1 && rs==18 && (editpc || poly) && dsize==0) ||
                 (word[70:69]==1 && rs==18 && crc && dsize==2) ||
                 (word[70:69]==1 && rs==6'h2e) ||
                 // R[TEMP0..7].SIZ includes the CVTDF exponent increment
                 // in TEMP5 (FLOAT.MIC p.288) independently of the opcode.
                 (word[70:69]==1 && rs<8) ||
                 // DEFIN.MIC GPR.R uses RNUM independently of OSR.
                 // EDIV 0467 restores the quotient register while OSR
                 // still describes the remainder (INTLOG.MIC p.236).
                 (word[70:69] == 1 && (dsize == 2 || cm_decode || adawi || unary || acb || arithmetic || negate || move || narrow || convert || float_integer || clear_op) &&
                  (rs == 6'h33 || (cm_decode && rs==6'h3b) || (rs == 6'h31 && dst_rmode)))))
            scratch[r_index] <= word[70:69] == 2 ? wbus :
                                dsize == 0 ? {rbus[31:8],wbus[7:0]} :
                                dsize == 1 ? {rbus[31:16],wbus[15:0]} : wbus;
    end
    // MP.MTPR.DONE sets NZ on the original source (CMT098 p.873).
    // Preserve the two predicates across Q_D and other uses of Q as
    // temporary storage. TBCK sets CC earlier on the VA write.
    reg [1:0] mtpr_nz;
    always @(posedge clk) begin
        if (reset) mtpr_nz <= 0;
        else if (commit && select_ipr && mtpr) mtpr_nz <= {q[31],~|q};
    end
    // Subtract sets C on borrow. The result sign and both operand
    // signs determine carry and overflow without a second full adder.
    wire [4:0] sign_bit = dsize == 0 ? 5'd7 : dsize == 1 ? 5'd15 : 5'd31;
    wire lhs_sign = use_q ? mbus[sign_bit] : rbus[sign_bit];
    wire rhs_sign = use_q ? q[sign_bit] : mbus[sign_bit];
    wire operand_zero = dsize == 0 ? ~|mbus[7:0] : dsize == 1 ? ~|mbus[15:0] : ~|mbus;
    wire result_sign = wbus[sign_bit];
    wire math_z = dsize == 0 ? ~|wbus[7:0] : dsize == 1 ? ~|wbus[15:0] : ~|wbus;
    // DC610 tables 2–6. Orders using Q and M present the size-selected
    // ALU carry and overflow, and all four byte zero signals, to CCC.
    wire cc_a=word[57:50]==8'he4 ? rbus[sign_bit] : mbus[sign_bit];
    wire add_c=cc_a==q[sign_bit] ? cc_a : !result_sign;
    wire add_v=cc_a==q[sign_bit] && result_sign!=cc_a;
    // TD Fig. 2-119, DC610 p.94. CCBR sees the state from the
    // preceding D clock. Compare signs substitutes only the low bit.
    wire signed_less = result_sign ^ (word[57:48]==10'h390 && add_v);
    assign ccbr = word[32:25]==8'h46 ? {alu_state[1],signed_less} :
                  word[32:31]==3 || word[30:25]==6 ? alu_state :
                  {signed_less,math_z};
    always @(posedge clk) begin
        if (reset) alu_state <= 0;
        else if (commit && !word[76] && word[30:25]==6) begin
            case (word[32:31])
                // ECKAB 09D includes digit 25 and tests byte zero.
                0: alu_state <= {wbus[0] && wbus[3:0]!=7 && wbus[3:0]!=15,math_z};
                2: alu_state <= {!add_c,math_z};
                3: alu_state <= {signed_less,math_z};
                default: ;
            endcase
        end
    end
    wire [3:0] alu_flags;
    ka750_cc_mux cc_mux(.opcode(ir),.compat(compatibility_mode),.second(word[32]),
        .old_flags(nzvc),.bus(wbus),.negative(result_sign),.zero(math_z),
        .overflow(add_v),.carry(add_c),.flags(alu_flags));
    wire float_borrow = rbus[31]!=mbus[31] ? (word[53] ? mbus[31] : rbus[31]) : wbus[31];
    wire subtract = ir[1] || sbwc;
    wire math_v = (lhs_sign ^ result_sign) && ((lhs_sign ^ rhs_sign) == subtract);
    wire math_c = subtract ? (lhs_sign != rhs_sign ? rhs_sign : result_sign) :
                          (lhs_sign == rhs_sign ? lhs_sign : !result_sign);
    always @(posedge clk) begin
        if (reset) psw_controls <= 0;
        else if (commit && driven && word[30:26]==0) psw_controls <= wbus[7:4];
    end

    // CMT098 pp.212,457. A plain IRD1 has neither an ALU result
    // nor a condition-code operation. The previous store has
    // already recorded its flags, even if XB needed another cycle.
    wire dispatch_only = native && word[57:48]==10'h364 && word[30:25]==6'h02 &&
                         word[24:20]==7 && word[32:31]==0;
    // DC610 p.92. FPA21 DC643 sources Z/V independently of
    // the WBUS driver. CCOP can follow a faulting read on a later
    // M clock, after the read itself was inhibited by UTR.
    wire fp_cc_op = ir[7:6]==2'b01 &&
        (!ir[4] || (!ir[3] && ir[1:0]==1) || ir[3:1]==3'b010);
    wire fp_status_valid = fp_read && fp_valid;
    wire fp_status_v = fp_to_int || emod ? fp_int_overflow : !fp_compare && fp_overflow;
    wire fp_status_z = fp_compare ? fp_compare_zero :
                       !fp_status_v && (fp_to_int ? !(|fp_result) : !(|fp_result[14:7]));
    // Until a result has been read, IR alone cannot supply FP status.
    // ECKAB 095 exercises CCC with a floating opcode and no FPA read.
    reg fp_zv_valid;
    reg [1:0] fp_zv;
    always @(posedge clk) begin
        if(reset || processor_init || (commit && decode)) fp_zv_valid<=0;
        else if(advance && fp_status_valid) fp_zv_valid<=1;
        if(reset || processor_init || (commit && decode)) fp_zv<=0;
        else if(advance && fp_status_valid) fp_zv<={fp_status_z,fp_status_v};
    end
    wire quad_zero_only = (movq || emul) && word[32:31]==1 && rs==6'h31;
    // VARM Ch. 9, scans 312-325. CM reuses native IR values. Decode
    // single-operand functions without IR3 (byte), and double-operand
    // functions without IR4 (source register bit) or IR3.
    wire cm_min = cm_byte ? wbus[7:0]==8'h80 : wbus[15:0]==16'h8000;
    wire cm_max = cm_byte ? wbus[7:0]==8'h7f : wbus[15:0]==16'h7fff;
    wire cm_ones = cm_byte ? &wbus[7:0] : &wbus[15:0];
    // CMODE.MIC CMP/SUB. A memory destination uses Q for the
    // saved source and M for the fetched destination. Register
    // destinations use M and R. ALPCTL selects the operand pair.
    wire cm_src_sign = word[55] ? q[sign_bit] : mbus[sign_bit];
    wire cm_dst_sign = word[55] ? mbus[sign_bit] : rbus[sign_bit];
    wire cm_equal_sign = cm_src_sign==cm_dst_sign;
    // VARM scan 316. Capture the bit shifted out before the CM
    // sign-extension order replaces the ALU inputs (ASR and ASRB).
    reg cm_out;
    always @(posedge clk)
        if(reset) cm_out<=0;
        else if(commit && cm_decode && word[63:58]==32 && word[57:48]==10'h164)
            cm_out<=mbus[0];
    // CMODE.MIC, ROL retains the outgoing sign above the result.
    // ROR shifts the prepared M operand, with PSL.C above the sign.
    wire cm_left_out = cm_byte ? wbus[8] : wbus[16];
    reg [3:0] cm_flags;
    reg cm_flags_valid;
    always @* begin
        cm_flags_valid=1;
        cm_flags={result_sign,math_z,1'b0,nzvc[0]};
        case(ir & 8'hf7)
            8'h82: cm_flags=4'b0100; // CLR
            8'h83: cm_flags[0]=1; // COM
            8'h84: cm_flags[1:0]={result_sign ^ mbus[0],mbus[0]}; // ROR
            8'h85: cm_flags[1:0]={result_sign ^ cm_left_out,cm_left_out}; // ROL
            // CMODE.MIC 41381. ASH starts with C clear, then the
            // microcode sets C only if the last bit shifted out was one.
            8'h64,8'h74,8'h66,8'h76: cm_flags[0]=0;
            // CM.MUL forms N:Z from the high half then folds in
            // low-half zero. The microcode merges C via FLAG1.
            8'h60,8'h70: cm_flags=word[32] ?
                {nzvc[3],nzvc[2] && math_z,2'b00} : {result_sign,math_z,2'b00};
            8'h61,8'h71: ; // XOR preserves C (VARM scan 327)
            8'ha5,8'hb4,8'hb5: ; // MFPI/MFPD, MTPI/MTPD and SXT
            8'hf1,8'hf3,8'hf5,8'hf7: cm_flags[0]=0; // SWAB, all destination modes
            8'h95: cm_flags[1:0]={result_sign ^ cm_src_sign,cm_src_sign}; // ASL
            8'h94: cm_flags[1:0]={result_sign ^ cm_out,cm_out}; // ASR
            8'h92: cm_flags[1]=cm_min; // INC
            8'h93: cm_flags[1]=cm_max; // DEC
            8'ha2: cm_flags[1:0]={cm_min,!math_z}; // NEG
            8'ha3: cm_flags[1:0]={cm_min,math_z} & {2{nzvc[0]}}; // ADC
            8'hb2: cm_flags[1:0]={cm_max,cm_ones} & {2{nzvc[0]}}; // SBC
            8'hb3: cm_flags[0]=0; // TST
            default: begin
                if(ir[7:5]!=3'b010) cm_flags_valid=0;
                else case(ir[2:0])
                    1,3,4,5: ; // MOV, BIT, BIC, BIS
                    2: cm_flags[1:0]={!cm_equal_sign && result_sign!=cm_src_sign,
                                       cm_equal_sign ? result_sign : cm_dst_sign};
                    6: if(ir[3]) // SUB reverses CMP operand order
                           cm_flags[1:0]={!cm_equal_sign && result_sign!=cm_dst_sign,
                                          cm_equal_sign ? result_sign : cm_src_sign};
                       else cm_flags[1:0]={cm_equal_sign && result_sign!=cm_src_sign,
                                           cm_equal_sign ? cm_src_sign : !result_sign};
                    default: cm_flags_valid=0;
                endcase
            end
        endcase
    end
    reg [3:0] next_nzvc;
    always @* begin
        next_nzvc=nzvc;
        if (reset) next_nzvc = 0;
        // CCMISC/SETV.CCBR_SIGND (ECKAB 7446) is independent of IR.
        else if(commit && word[77:76]==0 && word[32:25]==8'h47) next_nzvc[1] =1;
        // SET V is a control strobe and does not drive WBUS.
        else if (commit && (((ashl || ashq || multiply || index_op || divide || ediv || emod || float_integer) && native) || mtpr ||
                            (ir==8'h2f && word[32:25]==8'h87) ||
                            ((cvtpt || cvtps || cvtsp || cvttp || divp || mulp || addsubp || cvtpl) && word[32:25]==8'h47)) &&
                 word[30:25]==6'h07) next_nzvc[1] = 1;
        else if (commit && driven && !dispatch_only) begin
            if (word[30:25] == 0 || word[30:25] == 1 || word[30:25] == 5) next_nzvc = wbus[3:0];
            else if(cm_decode && cm_flags_valid && word[77:76]==0 &&
                    (word[32:31]==1 || word[32:31]==2) &&
                    (word[30:25]==6'h2e || word[30:25]==2))
                next_nzvc=cm_flags;
            else if((maintenance_cycle || cm_decode) && word[77:76]==0 &&
                    (word[32:31]==1 || word[32:31]==2) && word[30:25]==2)
                next_nzvc =alu_flags;
            // CMT098 CHARTS.MIC p.50 note 2 and FLOAT.MIC p.269.
            // Low word holds sign and exponent. When that word ties,
            // the borrow from the high fraction word breaks the tie.
            else if (fp_read && fp_compare && word[32:31]==2)
                next_nzvc = {wbus[15],fp_compare_zero,2'b00};
            else if ((cmpf || cmpd) && word[32:31]==2)
                next_nzvc = {wbus[15] || (wbus[15:0]==0 && float_borrow),~|wbus,2'b00};
            else if ((cmpf || cmpd) && word[32:31]==1)
                // CMPD rotates the trailing words before the unsigned subtraction.
                next_nzvc = {cmpd ? float_borrow : wbus[15],~|wbus,2'b00};
            // PRLDSV.MIC p.894 drives 1 for access, 0 for denial.
            // EK-GA750-RM-001 p.106 CCOP2 preserves carry.
            else if (probe_op && word[32:31]==2)
                next_nzvc = {1'b0,wbus==0,1'b0,nzvc[0]};
            // CMT098 pp.240–241. Overflow writes the result first and
            // follows IL.MULSETV (p.223), even when the result is zero.
            else if (ediv && word[32:31]==1 && word[75:71]==5'h0c)
                next_nzvc = {result_sign,math_z,2'b00};
            else if ((multiply || index_op || divide) && word[24:20]==5'h1a)
                next_nzvc = {result_sign,math_z,2'b00};
            else if (multiply && native && word[57:48]==10'h224)
                next_nzvc[1] = |wbus;
            else if (ashl && word[70:69]==2 && rs==6'h31 && word[32:31]==1)
                next_nzvc = {wbus[31],~|wbus,2'b00};
            // CMT098 p.439. Test the isolated bit before adding
            // the starting position. Z means no bit was found.
            else if (find_bit && (word[63:58]==6'h27 || word[63:58]==6'h2c) && word[32:31]==1)
                next_nzvc = {1'b0,~|wbus,2'b00};
            else if (extract_field && native)
                next_nzvc[3:1] = {wbus[31],~|wbus,1'b0};
            // DECIMAL.MIC p.733. Final digit addition or negation.
            // The overflow path sets V separately on p.734.
            else if ((cvtpl || cvtlp) && word[32:31]==1)
                next_nzvc = {wbus[31],~|wbus,2'b00};
            else if (test_op && native)
                next_nzvc = {result_sign,math_z,2'b00};
            // CONTRL.MIC p.467. OS.MOD reads the memory index into
            // MDR after saving the step in Q. Preserve C on writeback.
            else if (acb && word[24:20]==5'h18 && word[57:48]==10'h090)
                next_nzvc[3:1] = {result_sign,math_z,(mdr[sign_bit]==q[sign_bit]) &&
                             (q[sign_bit]!=result_sign)};
            // CONTRL.MIC p.469. Preserve C while adding the step
            // to the index. The following signed tests only drive CCBR.
            else if (acb && rs==6'h33 && word[57:48]==10'h010)
                next_nzvc[3:1] = {result_sign,math_z,(mdr[sign_bit]==rbus[sign_bit]) &&
                             (rbus[sign_bit]!=result_sign)};
            else if (aob && word[70:69]==3 && word[24:20]==5'h18 && word[32:31]==2)
                next_nzvc[3:1] = {wbus[31],~|wbus,mdr==32'h7fffffff};
            else if (aob && word[70:69]==2 && rs==6'h33 && word[32:31]==2)
                next_nzvc[3:1] = {wbus[31],~|wbus,rbus==32'h7fffffff};
            else if (sob && but_code == 6'h35)
                next_nzvc[3:1] = {wbus[31],~|wbus,sob_index==32'h80000000};
            // BIT shares CMP's source modes but preserves carry.
            else if (compare && ir[1] && native)
                next_nzvc[3:1] = {result_sign,math_z,1'b0};
            // CMP computes src1 - src2, with the opposite operand
            // order to SUB. N and C report signed and unsigned less-than.
            // FLOAT.MIC pp.421–422. Both the seed and each byte set NZ and clear VC.
            else if(crc && word[32:31]==2 && rs==16)
                next_nzvc = {wbus[31],wbus==0,2'b0};
            // CHAR.MIC pp.550,591–592. SCANC/SPANC test the residual count.
            else if(scan_span && rs==16 && word[32:31]==2)
                next_nzvc = {1'b0,~|wbus[15:0],2'b00};
            // CHAR.MIC pp.553,596–599. MATCHC sets Z when the
            // remaining object length is zero. N, V and C are clear.
            else if(matchc && word[32:31]==1 && (rs==18 || rs==16))
                next_nzvc = {1'b0,~|wbus[15:0],2'b00};
            // CHAR.MIC pp.552,594–595. Both instructions set Z from
            // the remaining word count, including the SKPC exit at AFF.
            else if(locc_skpc && rs==16 && word[32:31]==1)
                next_nzvc = {1'b0,~|wbus[15:0],2'b00};
            // CHAR.MIC p.547 CCOP1 compares the original word lengths.
            else if((movc5 || translate_string) && word[57:48]==0 && word[32:31]==1)
                next_nzvc = {mbus[15]!=rbus[15] ? mbus[15] : wbus[15],~|wbus[15:0],1'b0,wbus[31]};
            else if(movc3 && word[57:48]==10'h200 && word[32:31]==2)
                next_nzvc = {wbus[31],~|wbus,1'b0,d<rbus};
            // CMPC3 compares source and destination bytes on CCOP1.
            // A longword mismatch is retried bytewise in CHAR.MIC.
            // CHAR.MIC pp.586–587. Source 1 in XB precedes the fill
            // byte in TEMP5, reversing the usual string comparison.
            else if(ir==8'h2d && word[32:31]==1 && word[57:48]==10'h140)
                next_nzvc = {mbus[7]!=rbus[7] ? mbus[7] : wbus[7],~|wbus[7:0],1'b0,
                         mbus[7]!=rbus[7] ? rbus[7] : wbus[7]};
            else if((cmpc3 || ir==8'h2d) && word[32:31]==1 && word[30:25]==2)
                next_nzvc = word[57:48]==10'h300 ? 4'b0100 :
                        {rbus[7]!=mbus[7] ? rbus[7] : wbus[7],~|wbus[7:0],1'b0,
                         rbus[7]!=mbus[7] ? mbus[7] : wbus[7]};
            // MISQUE.MIC p.521. CCOP1 compares the neighbours.
            // CCOP2 sets V when the entry is its own predecessor.
            else if(remque && word[57:48]==0 && word[32:31]==1)
                next_nzvc = {$signed(mbus)<$signed(rbus),mbus==rbus,1'b0,mbus<rbus};
            else if(remque && native && word[32:31]==2)
                next_nzvc[1] = mbus==rbus;
            // MISQUE.MIC p.519. CCOP1 compares the original
            // successor and predecessor, saved in TEMP4 and TEMP2.
            else if(insque && native && word[32:31]==1)
                next_nzvc = {$signed(mbus)<$signed(rbus),mbus==rbus,1'b0,mbus<rbus};
            // CMPV and CMPZV use R[TEMP2] - MDR, reversing the sign inputs
            // relative to CMP's MDR - R or Q - MDR.
            else if ((compare_field || (case_op && osr[7:4]!=5)) && native)
                next_nzvc = {lhs_sign != rhs_sign ? lhs_sign : result_sign,
                         math_z,1'b0,lhs_sign != rhs_sign ? rhs_sign : result_sign};
            else if ((compare || case_op) && native) begin
                next_nzvc = {lhs_sign != rhs_sign ? rhs_sign : result_sign,
                         math_z,1'b0,lhs_sign != rhs_sign ? lhs_sign : result_sign};
            end
            else if (bit_modify && (word[57:48]==10'h034 || word[57:48]==10'h0b4 ||
                                    word[57:48]==10'h0a4 || word[57:48]==10'h024 ||
                                    word[57:48]==10'h0b8 || word[57:48]==10'h03c) &&
                     word[32:31]==2 && word[70:69]!=0)
                next_nzvc[3:1] = {result_sign,math_z,1'b0};
            // ADD3 and SUB3 set NZVC when saving TEMP1, before OS.WRT1
            // uses the ALU to calculate the destination (CMT098 pp.215,217).
            else if ((adawi && native && word[32:31]==2) || save_sum || (arithmetic && native && (word[70:69]==1 || ir[7:1]==7'h6c) && word[77:76]==0))
                next_nzvc = {result_sign,math_z,math_v,math_c};
            else if (mtpr && native && word[32:31]==2)
                next_nzvc[3:1] = {mtpr_nz,1'b0};
            else if (mtpr && word[30:25]==6'h25 && word[32:31] == 2)
                next_nzvc[3:1] = {wbus[31],~|wbus,1'b0};
            // INTLOG.MIC p.213. Both the register and memory results
            // use the rotate shifter. Only the latter sets CCOP2.
            else if ((native && pushl) || (rotl && word[63:58]==6'h21 && word[70:69]==2 && word[57:48]==10'h370))
                next_nzvc[3:1] = {result_sign,math_z,1'b0};
            // INTLOG.MIC p.209. CCOP1 samples the truncated result.
            // CCOP2 tests the full sign-extension XOR, stripped to 16 bits for CVTWB.
            else if (float_integer && word[32:31]==1 && rs==6'h31)
                next_nzvc = {result_sign,math_z,fp_read && fp_int_overflow,1'b0};
            else if (narrow && word[32:31]==1 && but_code==6'h22)
                next_nzvc = {result_sign,math_z,2'b00};
            else if (narrow && native && word[32:31]==2)
                next_nzvc[1] = |wbus;
            // EK-KA750-TD-002 p.318. Widening CVT clears C and V.
            else if (signed_widen && native)
                next_nzvc = {result_sign,math_z,2'b00};
            // EMUL combines the high and low halves for Z and clears VC.
            else if (ashq && word[32:31]==1 && word[24:20]==26)
                next_nzvc = {1'b0,~|wbus,2'b00};
            else if (ashq && word[32:31]==2 && (rs==6'h3d || word[24:20]==24))
                next_nzvc = {wbus[31],nzvc[2] && ~|wbus,2'b00};
            // EMUL finishes flags at CCOP2 before storing the upper
            // result. The final IRD1 has no condition-code strobe.
            else if (emul && word[32:31]==2 && rs==6'h02)
                next_nzvc = {wbus[31],nzvc[2] && ~|wbus,2'b00};
            else if (clrq && native)
                next_nzvc[3:1] = 3'b010;
            // IL.MOVQ records low-half zero on CCOP1. CCOP2
            // combines it with the high half without rereading TEMP1.
            // FLOAT.MIC pp.262–264. CCOP2 uses the first word and preserves C.
            else if (cvtfd && word[32:31]==1 && rs==6'h31)
                next_nzvc = {wbus[15],~|wbus,2'b00};
            else if (poly && rs==16 && word[32:31]==1)
                next_nzvc = {wbus[15],~|wbus[14:7],2'b00};
            else if ((emod || dadd || dmul || ddiv || fmath || cvtlf || exact_float || cvtdf) && word[32:31]==1 && rs==6'h31)
                next_nzvc = {wbus[15],~|wbus[14:7],2'b00};
            // MNEGF/D use CCOP1 on the first longword and clear C.
            else if (float_move && ir[1] && word[32:31]==1 && rs==6'h31)
                next_nzvc = {wbus[15],~|wbus[14:7],2'b00};
            else if (float_move && word[32:31]==2 && rs==6'h31)
                next_nzvc[3:1] = {wbus[15],wbus[14:7]==0,1'b0};
            else if (quad_zero_only)
                next_nzvc[2] = ~|wbus;
            else if (movq && native)
                next_nzvc[3:1] = {wbus[31],nzvc[2] && ~|wbus,1'b0};
            // A nonzero operand borrows from zero. Only the minimum
            // signed value retains its sign bit under negation.
            else if (negate && native && word[32:31]==1)
                next_nzvc = {result_sign,math_z,result_sign && (word[24:20]==24 ? q[sign_bit] : mbus[sign_bit]),!math_z};
            else if (is_mcom(ir) && native && word[32:31]==2)
                next_nzvc[3:1] = {result_sign,math_z,1'b0};
            // MOV uses CCOP2. C is preserved, V is cleared.
            else if (word[77:76] == 0 && word[32:31] == 2 && (move || convert || mfpr || clear_op) &&
                     word[70:69] == 1 && rs == 6'h31)
                next_nzvc[3:1] = {result_sign,math_z,1'b0};
            else if (word[77:76] == 0 && word[32:31] == 1 && unary &&
                     word[70:69] == 1 && rs == 6'h31)
                next_nzvc = {result_sign,math_z,mbus[sign_bit]==ir[0] && result_sign!=ir[0],
                         ir[0] ? operand_zero : math_z};
        end
        if(commit && maintenance_cycle && !compatibility_mode && fp_available &&
           fp_cc_op && word[30:25]==2 && (word[32:31]==1 || word[32:31]==2)) begin
            // ECKAB6 lines 6575-76: the FPA owns Z from decode,
            // including the interval before any data order.
            next_nzvc[2]=fp_status_valid ? fp_status_z : fp_zv[1];
            if(fp_status_valid || fp_zv_valid)
                next_nzvc[1]=fp_status_valid ? fp_status_v : fp_zv[0];
        end
    end
    always @(posedge clk) nzvc<=next_nzvc;

    // TD figure 2-119. CC CTRL A/F select WB and SETV, C/E select
    // the ALU. An FP750 result supplies its own exception status.
    wire cc_set_v=word[32:25]==8'h47 && !word[76];
    wire cc_alu=!word[76] && (word[32:31]==1 || word[32:31]==2) &&
                word[30:25]!=0 && word[30:25]!=1 && word[30:25]!=4 &&
                word[30:25]!=6 && word[30:25]!=7;
    // MOVQ and EMUL low-half CCOP1 update Z only. The V bit retained from the
    // preceding instruction is not a new overflow (EVKAB MOVQ).
    wire trap_cc=cc_set_v || (driven && (word[30:25]==5 || (cc_alu && !fp_read && !quad_zero_only)));
    wire integer_enabled=iv_op && psw_controls[1];
    wire decimal_enabled=dv_op && psw_controls[3];
`ifdef KA750_RDM
    wire vector_atcr_read,vector_fptcr_read;
`else
    wire vector_atcr_read=0,vector_fptcr_read=0;
`endif
    // TD WCTRL/FPTCR clears the request. ECKAB6 5704-07
    // reads the overflow code after the microtrap inhibited retirement.
    always @(posedge clk) begin
        if(reset || processor_init) begin
            fp_trap_pending<=0;
            fptcr<=0;
        end else if(vector_fptcr_read || (commit && read_fptcr))
            fp_trap_pending<=0;
        else if(trap && fp_fault && vector_bits==4'hc)
            fptcr<=fp_reserved ? 3'd0 : fp_divzero ? 3'd4 : fp_overflow ? 3'd3 : 3'd5;
        else if(commit && maintenance_cycle && fp_read && fp_to_int && fp_int_overflow && psw_controls[1]) begin
            fptcr<=1;
            fp_trap_pending<=1;
        end
    end
    wire read_atcr=!word[76] && word[32:25]==8'h07;
    // ECKAB 09C reads code 6 after masked integer operations. Only
    // enabled operations update the code. Reading clears the request,
    // while the code survives both a read and processor initialization.
    always @(posedge clk) begin
        if(reset) atcr_decimal<=0;
        if(reset || processor_init || vector_atcr_read || (commit && read_atcr)) overflow_pending<=0;
        else if(commit && trap_cc && !compatibility_mode &&
                (integer_enabled || decimal_enabled)) begin
            atcr_decimal<=decimal_enabled;
            if(next_nzvc[1]) overflow_pending<=1;
        end
    end
    // ECKAB 06E, DC611 command/status. Bit 20 sets HALT,
    // bit 22 clears it and reports the current latch on a read.
    wire [31:0] con_register;
    assign console_data=crar==3 ? {8'b0,console_cold,console_halt,22'b0} : con_register;
    ka750_console #(.BIT_CLOCKS(BIT_CLOCKS)) console(
        .clk(clk), .reset(reset), .crar(crar),
        .read_enable(commit && word[30:25] == 6'h1e), .write_enable(console_write),
        .write_data(wbus), .read_data(con_register), .rx_valid(rx_valid),
        .rx_data(rx_data), .rx_take(rx_take), .tx(tx), .tx_ready(tx_ready), .interrupt_req(console_irq));

    // BUS/PRINIT includes IOINIT. Preserve the separately programmed
    // address registers until a LOADCRAR or LOADTRAR microorder.
    assign processor_init = commit && word[24:20] == 5'h01;
    assign io_init = processor_init || (commit && word[24:20] == 5'h03);
    assign console_write = commit && driven && word[30:25] == 6'h16;
    assign tu58_read = commit && word[30:25] == 6'h1f;
    assign memscr_write = commit && driven && word[30:25] == 6'h30;
    assign tu58_write = commit && driven && word[30:25] == 6'h17;
    always @(posedge clk) begin
        if (reset) begin
            crar <= 0;
            trar <= 0;
        end else if (commit && driven) begin
            if (word[30:25] == 6'h12) crar <= wbus[23:22];
            if (word[30:25] == 6'h13) trar <= wbus[23:22];
        end
    end

    // MEMSCAR selects four-bit windows on WBUS<27:24>.
    always @(posedge clk) begin
        if (reset || processor_init) begin
            memscar <= 0;
            cache_disabled <= 0;
            cache_write_only <= 0;
        end else if (commit && driven && word[30:25] == 6'h34)
            memscar <= wbus[27:24];
        else if (memscr_write) begin
            if (memscar == 6) cache_disabled <= wbus[24];
            if (memscar == 14) cache_write_only <= wbus[24];
        end
    end

    // A microtrap replaces the current order with a vector fetch.
    // It clocks the sequencer and CSTRP without committing the inhibited
    // datapath operation (DC628 table 2, ECKAB 1680–1704).
    always @(posedge clk) begin
        if (reset) before_issue <= 0;
        else if (trap || service_vector || (order_complete && word[14]))
            before_issue[depth + 4'd1] <= trap && (fetch_result || fetch_error);
    end
    wire sequencer_advance=order_complete || trap || service_vector || ipr_fault || (external_enable && advance);
    // DC630 (GA750 pp.159–162) latches the pulse until service.
    always @(posedge clk) begin
        if(reset || processor_init) begin
            aclo_sample<=0;
            aclo_previous<=0;
            power_armed<=0;
            power_pending<=0;
        end else if(order_complete || service_vector || trap) begin
            aclo_sample<=aclo;
            aclo_previous<=aclo_sample;
            if(rsbc) power_armed<=1;
            if(power_vector || (vector_ack && irq_code==3'd7)) power_pending<=0;
            else if((power_armed || rsbc) && aclo_sample && !aclo_previous) power_pending<=1;
        end
    end
`ifdef KA750_RDM
    assign dcs_advance=sequencer_advance;
`endif
    ka750_control #(.IMAGE(IMAGE), .WITH_PCS(WITH_PCS)) control(
`ifdef KA750_RDM
        .ccs_scan(ccs_scan),.scan_address(scan_address),.scan_error(scan_error),.scan_word(scan_word),
        .vector_fptcr_read(vector_fptcr_read),.vector_atcr_read(vector_atcr_read),.dcs_execute(dcs_execute),.diagnostic_word(diagnostic_word),.cpu_next(cpu_next),
`endif
        .patch_lookup(patch_lookup), .patch_redirect(patch_redirect), .patch_slices(patch_slices),
        .clk(clk), .reset(reset), .advance(sequencer_advance),
        .external_enable(external_enable || ipr_fault),
        .external_address(ipr_fault ? ipr_vector : external_address),
        .branch_mask(branch_mask), .but_code(but_code), .ird_address(defer_fetch ? 11'h722 : dispatch),
        .ird_count(ird_count), .enable_uvect(trap || int_vector), .do_service(service_vector),
        .vector_bits(arithmetic_vector ? 4'h1 : fp_trap_vector ? 4'h2 : power_vector ? 4'h7 : we_vector ? 4'h6 : crd_vector ? 4'h4 : interval_vector ? 4'h3 : ubi_vector ? 4'h2 : console_vector ? 4'h1 : software_vector ? 4'h0 : timer_vector ? 4'h4 : halt_vector ? 4'h6 : trace_vector ? 4'h5 : vector_bits),
        .address(address), .word(word), .present(present),
        .parity_error(parity_error), .stack_pointer(depth));
    // Resolve IDEP only in the datapath. Long literals repurpose the
    // size bits as data, and control store parity covers the raw word.
    wire [4:0] datapath_misc = fp_d_fallback ? 5'h00 : word[75:71];
    wire [79:0] datapath_word = word[77:76] == 3 ? word :
        {word[79:76],datapath_misc,word[70:42],stream_size,word[39:0]};
    wire [31:0] flow_wbus;
    wire flow_driven;
    // KA750 TD pp.2-244–246. CCS 14 supplies a free-running 1 MHz
    // reference. Count FPGA clocks, including DDR wait cycles.
    localparam integer PHASE_BITS = CLOCKS_PER_US<=1 ? 1 : $clog2(CLOCKS_PER_US);
    reg [PHASE_BITS-1:0] timer_phase;
    wire usec = timer_phase == PHASE_BITS'(CLOCKS_PER_US-1);
    always @(posedge clk)
        if(reset || usec) timer_phase <= 0;
        else timer_phase <= timer_phase + 1'b1;
    wire [31:0] timer_data;
    ka750_tok timer(.clk(clk), .b_edge(advance), .reset(reset || processor_init), .usec(usec), .commit(commit),
        .wctrl(word[30:25]), .wbus(wbus), .data(timer_data), .drive(timer_drive),
        .service(timer_service), .interrupt_req(timer_irq));
    wire read_grant_ipl = word[30:25]==6'h33 && granting;
    wire toy_drive;
    wire [31:0] toy_data;
    // The UBI oscillator continues through CPU reset, independent of ICCS.
    reg [PHASE_BITS-1:0] toy_phase=0;
    wire toy_usec=toy_phase==PHASE_BITS'(CLOCKS_PER_US-1);
    always @(posedge clk) toy_phase <= toy_usec ? 0 : toy_phase+1'b1;
    ka750_toy toy(.seed(toy_seed), .base(toy_base), .clk(clk), .usec(toy_usec), .commit(commit && !reset),
        .wctrl(word[30:25]), .wbus(wbus), .drive(toy_drive), .data(toy_data));
    // DC611 CON, ECKAB lines 2896–2911 and 3153–3168. The address
    // latches load from bits 23:22 but read back on bits 25:24.
    wire read_con_addr=word[77:76]!=3 && word[30:26]==5'h0d;
    wire [1:0] con_addr=word[25] ? trar : crar;
    assign wbus = WITH_MAINT && wd_drive ? wd : read_fptcr ? {29'b0,fptcr} : read_atcr ? (atcr_decimal ? 32'd6 : 32'd1) : read_con_addr ? {6'b0,con_addr,24'b0} : fp_read ? fp_result : toy_drive ? toy_data : read_grant_ipl ? {11'b0,bus_ipl,16'b0} : timer_drive ? timer_data : read_rnum ? {28'hfffffff,rnum} : rbs_output ? {{28{maintenance_cycle}},rbs_data} : flow_wbus;
    assign driven = read_fptcr || read_atcr || read_con_addr || read_rnum || fp_read || toy_drive || read_grant_ipl || timer_drive || rbs_output || flow_driven;
    // A partial arithmetic bench does not represent an installed board.
    localparam FP_INSTALLED = WITH_FP_MULF && WITH_FP_MULD && WITH_FP_ADD && WITH_FP_DIV;
    ka750_flow flow(.srk_status(srk_status),
        .resolved_wbus(wbus),
        .fpa_present(FP_INSTALLED && fp_available),
        .clk(clk), .reset(reset), .execute(retire && !return_inhibit), .word(datapath_word), .pc_after_stream(pc + {29'b0,bytes}),
        .mbus(mbus), .rbus(rbus), .console_data(console_data), .memscr(selected_scr), .status_data({compatibility_mode,trace_pending,2'b0,fpd,status_data[26:8],psw_controls,nzvc}),
        .tu58_data(tu58_data),
        .but_code(defer_fetch ? 6'd0 : but_code), .commit(commit), .wbus(flow_wbus), .long_literal(long_literal),
        .driven(flow_driven), .va(va_latch), .d(d), .q(q), .step_count(step_count), .flag1(flag1),
        .branch_mask(flow_mask), .clear_cache(clear_cache), .clear_tb(clear_tb),
        .tb_address(tb_address));
    ka750_status status(
        .clk(clk), .cold_reset(reset), .commit(commit && driven),
        .operation(word[30:25]), .bus(wbus), .ipl(ipl), .software_level(software_level),
        .ast_level(ast_level), .interrupt_stack(interrupt_stack),
        .value(status_data), .mask(), .mode(current_mode), .prior_mode(), .rei(rei_check));
endmodule
