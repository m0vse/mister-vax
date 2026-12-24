"""Prepare a reproducible build copy; never edit pinned upstream submodules."""
import argparse
import json
import re
import shutil
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]


def normalize_literals(text):
    # Underscores are visual separators, never placeholder bits. Leading ones
    # after the radix are illegal in Verilog. Remove separators and excess zero
    # padding without changing any digit, bit width, x/z, or numeric value.
    def normalize(match):
        digits = match[2].replace('_', '')
        # Never trim zero padding before X/Z: a leading unknown would sign-fill
        # the sized literal with unknowns instead of extending it with zeros.
        if not any(c in digits.lower() for c in 'xz?'):
            digits = digits.lstrip('0') or '0'
        return match[1] + digits
    return re.sub(r"(\d+'[bBhH])([0-9a-fA-F_xXzZ?]+)", normalize, text)


def hoist_declarations(text):
    # These board/chip files have no functions/tasks/generate-local declarations.
    # Net declaration assignments remain continuous assignments at their old site.
    module_start = re.search(r'\bmodule\s+\w+\s*\(', text).start()
    pos = text.index(');', module_start) + 2
    header, body = text[:pos], text[pos:]
    declarations = []

    def hoist(match):
        declaration = match[0].strip()
        if declaration.startswith('wire ') and '=' in declaration:
            left, right = declaration[:-1].split('=', 1)
            declarations.append(left.rstrip() + ';')
            name = re.search(r'(\w+)\s*$', left)[1]
            return '\n    assign ' + name + ' =' + right + ';'
        declarations.append(declaration)
        return '\n'

    body = re.sub(r'^\s*(?:wire|reg)\s+[^;]+;', hoist, body, flags=re.M)
    return header + '\n    ' + '\n    '.join(declarations) + '\n' + body


def repair_sac_clock_control(text):
    # DC617 reference pp.291-293, SAC Table 4: the HALT transition uses the
    # preceding BASE CLOCK sample. Upstream declares this register but never
    # updates it, repeatedly re-triggering the STOP->STEP transition.
    marker = "    reg [1:0] delay_clk_ctrl_reg_h = 2'b0;"
    if text.count(marker) != 1:
        raise ValueError('SAC delayed-control repair anchor changed')
    return text.replace(marker, marker + "\n    `FF_N( base_clk_h, clk_ctl_h, delay_clk_ctrl_reg_h )")


def repair_sac_ird_counter(text):
    # DC617 §2.2.26: instruction fetch requires GEN DEST INH L high.
    text=replace_once(text,"( but_h == 3'h4 | but_h == 3'h5) & ~gen_dest_inh_l;",
                      "( but_h == 3'h4 | but_h == 3'h5) & gen_dest_inh_l;")
    # DC617 p.296 section2.2.33, p.298 Table7: M CLOCK L rising clocks
    # the internal D register, MSEQ INIT clears it directly, IRD1 drives 7
    # on the output while loading zero into the register. The original
    # two-clock process cannot describe that register or be synthesized.
    text=replace_once(text,'output reg [2:0] ird_ctr_h,','output wire [2:0] ird_ctr_h,')
    old="""always @ ( posedge ird1_h or posedge mclk_l ) begin
        if ( ird1_h == 1'b1 && mclk_l == 1'b0 )
            ird_ctr_h = 3'h7;
        else if ( ird_inc_h == 1'b1 )
            ird_ctr_h = ird_ctr_h + 3'h1;
    end"""
    new="""reg [2:0] ird_count_reg_h;
    wire ird_counter_enabled_h = do_service_l & ~utrap_ff_h;
    assign ird_ctr_h = (ird_counter_enabled_h & ird1_h) ? 3'd7 : ird_count_reg_h;
    always @(posedge mclk_l or negedge mseq_init_l) begin
        if (!mseq_init_l) ird_count_reg_h <= 0;
        else if (ird_counter_enabled_h) begin
            if (ird1_h) ird_count_reg_h <= 0;
            else if ((!ld_osr_l && (!but_cc_a_h || but_h<=3 || but_h==6)) ||
                     (ld_osr_l && psl_cm_h && but_cc_a_h && but_h==1 && ird_count_reg_h<=1))
                ird_count_reg_h <= ird_count_reg_h+1'b1;
        end
    end"""
    return replace_once(text,old,new)


def repair_sac_service_vectors(text):
    # DC617 pp.293–295, Tables 5/6: prioritize arithmetic, FP, timer,
    # console halt, external interrupt and trace in that order. The three
    # CS ADDR pins are active-low, wired alongside MSQ (MP01024 DPM14/17).
    text=replace_once(text,'~int_pend_l & (|trap_bus_h[5:2] | trap_bus_h[0])',
                      '~int_pend_l & ~|trap_bus_h[5:2]')
    start=text.index('    /* Trap priority encoder */')
    end=text.index('    assign do_service_l',start)
    return text[:start]+'''    /* Trap priority encoder: DC617 Table 6. */
    always_comb begin
        if (trap_bus_h[5]) tvec_h = 3'h1;
        else if (trap_bus_h[4]) tvec_h = 3'h2;
        else if (trap_bus_h[3]) tvec_h = 3'h4;
        else if (trap_bus_h[2]) tvec_h = 3'h6;
        else if (trap_bus_h[1]) tvec_h = 3'h0;
        else if (trap_bus_h[0]) tvec_h = 3'h5;
        else tvec_h = 3'h0;
    end
    assign cs_addr_oe_l = ~(but_svc_ff_h & trap_pend_h & addr_inh_l & ~cs_par_err_h);
    assign cs_addr_oe_h = ~cs_addr_oe_l;
    assign cs_addr_l = cs_addr_oe_h ? ~tvec_h : 3'b111;

'''+text[end:]


def repair_dpm_parity(text):
    # DPM20 Q4 (2N2369) inverts CS HNEXT PAR H before E12 input D3.
    original = 'par_h[1], cs_hnext_par_h, ubi_busf_par_h'
    if text.count(original) != 1:
        raise ValueError('DPM high-next parity repair anchor changed')
    return text.replace(original, 'par_h[1], ~cs_hnext_par_h, ubi_busf_par_h')


def repair_alp_bcd_bypass(text):
    # DEC D-BD-L0002-0-27, ALPCTL function chart: DQ=3 in BCD rows
    # 1/5, odd columns select WX<-BMUX directly, regardless of P/G.
    # EK-GA750-RM-001 p.63 describes this BMUX bypass. Suppress the
    # competing BCD-adjust select for these data-move opcodes.
    original = "assign wmux_bcda_en_h = \n\t\t(~bcd_op_l) &"
    if text.count(original) != 1:
        raise ValueError('ALP BCD bypass repair anchor changed')
    return text.replace(original, original + "\n\t\t(~dmove_h) &")


def repair_destination_inhibit_port(text):
    # DPM17 E69 DINH receives MIC07 GEN DEST INH L (connector B18), pin 29.
    # Both hierarchy boundaries must receive this external MIC signal.
    pattern = r'output(\s+)gen_dest_inh_l,'
    text, count = re.subn(pattern, r'input\1gen_dest_inh_l,', text)
    if count != 1:
        raise ValueError('DPM destination-inhibit port repair anchor changed')
    return text


def repair_srm_functions(text):
    # DEC SRM/DC613 Table 3, pp.335/337: RR uses R on both sides;
    # FP FRACT forces SB28 high in slice ID3; BCD SWAP preserves all bits
    # (CPU TD byte swap and ECKAB test 061). Conversion pin maps follow table 3.
    old = '~`PRI_EXTZ_RR: extz_bus_h <= { ~_mbus_l  , ~_mbus_l }'
    if text.count(old) != 1:
        raise ValueError('SRM RR repair anchor changed')
    text = text.replace(old, '~`PRI_EXTZ_RR: extz_bus_h <= { ~_rbus_l  , ~_rbus_l }')
    old = 'always @ ( extz_shf_h or sec_l or c8f_h or mbus_l)'
    if text.count(old) != 1:
        raise ValueError('SRM secondary sensitivity anchor changed')
    text = text.replace(old, 'always @*')
    replacements = {
        'SEC_BCDSWAP': "{1'b0, ~_mbus_l[1:0], ~_mbus_l[3:2], ~_mbus_l[5:4], ~_mbus_l[7:6]}",
        'SEC_FPFRACT': "{1'b0, (~_mbus_l[1] | c8f_h), ~_mbus_l[0], ~_mbus_l[7:6], ~_mbus_l[5:4], ~_rbus_l[7:6]}"}
    for name, value in replacements.items():
        pattern = r'(`'+name+r': sbus_sec_h <= )[^;]+;[^\n]*'
        text,count = re.subn(pattern, lambda m:m[1]+value+'; // DEC SRM Table 3', text)
        if count != 1:
            raise ValueError('SRM function repair anchor changed: '+name)
    anchor = '            //TODO: CVTPN'
    # There are two TODO groups; add the actual secondary decode in the last.
    pos = text.rfind(anchor)
    if pos < 0:
        raise ValueError('SRM conversion repair anchor changed')
    text = text[:pos]+"""            `SEC_CVTPN: sbus_sec_h <= {1'b0, ~_rbus_l[4], ~_mbus_l[2], ~_rbus_l[0], ~_mbus_l[3], ~_rbus_l[1], ~_mbus_l[0], ~_rbus_l[0], ~_mbus_l[1]};
            `SEC_CVTNP: sbus_sec_h <= {1'b0, ~_rbus_l[4], ~_rbus_l[6], ~_rbus_l[0], ~_rbus_l[2], ~_mbus_l[4], ~_mbus_l[6], ~_mbus_l[0], ~_mbus_l[2]};
"""+text[pos:]
    return text


def repair_spa_wbus(text):
    # SPA/DC616 p.304 section 2.3.13: these four WBUS outputs are
    # controlled by MSRC alone; RBS size maps to 1,2,4,8.
    anchor = "assign wbus_out_h = 4'b1111;//TODO: foo"
    if text.count(anchor) != 1:
        raise ValueError('SPA WBUS output repair anchor changed')
    text = text.replace(anchor, """assign wbus_out_h = dec_wbrnum_h ? rnum_h :
        dec_ldrbsp_h ? {1'b0,rbsp_h} :
        dec_read_rbs_h ? (4'b0001 << rbs_q_h[5:4]) : 4'b1111;""")
    # WB<-RBSP is a readback operation, not a load from WBUS.
    anchor = '.load_h(dec_ldrbsp_h),'
    if text.count(anchor) != 1:
        raise ValueError('SPA RBSP readback repair anchor changed')
    text = text.replace(anchor, ".load_h(1'b0),")
    # DC616 p.306: stack stores the RAM-R address on the RSPA pins.
    text = replace_once(text, 'rbs_d_h = { dec_push_add_h, dsize_h, rnum_h };',
                        'rbs_d_h = { dec_push_add_h, dsize_h, rspa_h };')
    text = replace_once(text, 'sparbsarray rbsmem(', 'sparbsarray rbsmem(\n        .phase_h(phase_h),')
    # DC616 p.312: SPASTA encodes the RNUM/operand and stack conditions.
    return replace_once(text, '//TODO: spa_sta', """wire rsrc_gpr_dst_h = !lit_0_h &&
        (rsrc_h[5:4] == 2'b01 || (rsrc_h[5:4] == 2'b11 && rsrc_h[3:2] != 2'b01 && rsrc_h[0]));
    assign spa_st_h = rsrc_gpr_dst_h ?
        ((dec_read_rbs_h || dec_rnum_ld_h || dec_ldrbsp_h) ? 2'b00 :
         rnum_h == 14 ? 2'b01 : rnum_h == 7 ? 2'b10 : rnum_h == 6 ? 2'b11 : 2'b00) :
        dec_rnum_ld_h ? (wbus_in_h <= 4 ? 2'b11 :
                        (wbus_in_h <= 7 || wbus_in_h >= 14) ? 2'b10 : 2'b00) :
        dec_read_rbs_h ? {rbs_q_h[6],1'b0} :
        dec_ldrbsp_h ? {1'b0,rbsp_h == 0} : 2'b00;""")


def repair_spa_pointer(text):
    # DC616 reference p.306: six storage locations, but a three-bit counter.
    # CLR RBSP/IFETCH clear with M CLK L low, independently of D CLK ENABLE.
    start = text.index('    /* RBSP update mux')
    end = text.index('\n\tassign q_h', start)
    return text[:start]+"""    wire rbsp_clear_h = zero_h & ~m_clk_l;
    wire rbsp_e_h = en_h & inc_h & ~zero_h;
    wire [2:0] next_h = rbsp_h + 3'h1;
    `FF_RESET_EN_P(m_clk_l, rbsp_clear_h, rbsp_e_h, next_h, rbsp_h)
"""+text[end:]


def repair_spa_stack(text):
    # DC616 §2.4.2: six physical words, independent three-bit counter.
    # The overrun decode is inferred from ECKAB 01F followed by 020.
    text = replace_once(text, 'module sparbsarray(', 'module sparbsarray(input phase_h,')
    text = replace_once(text, '//XXX: Mismatch with spec!', """// Keep the pointer visible as 6/7 but wrap storage onto the first pair.
    wire [2:0] slot_h = &addr_h[2:1] ? {2'b00,addr_h[0]} : addr_h;
    integer initial_entry;
    initial for(initial_entry=0; initial_entry<6; initial_entry=initial_entry+1)
        rbs_mem_h[initial_entry]=7'b0;""")
    text = replace_once(text, 'rbs_mem_h[ addr_h ]', 'rbs_mem_h[slot_h]')
    text = replace_once(text, 'rbs_mem_h[addr_h]', 'rbs_mem_h[slot_h]')
    text = replace_once(text, 'always @ ( negedge m_clk_l ) begin\n\tif ( en_h )',
        'always @(phase_h or m_clk_l or en_h or slot_h or d_h) begin\n    if (phase_h && m_clk_l && en_h)')
    return text


def repair_scratchpad_ram(text):
    # 74S189 truth table: asynchronous write while selected, data/address
    # changes remain effective; outputs are disabled in write mode.
    old = 'always @(nCS or nWE)'
    if text.count(old) != 1:
        raise ValueError('74S189 write repair anchor changed')
    text=text.replace(old,'always @(nCS or nWE or A or D)')
    old='assign nQ = (!nCS) ? (~stor[A]) : {4\'b1111};'
    if text.count(old) != 1:
        raise ValueError('74S189 read repair anchor changed')
    return text.replace(old,"assign nQ = (!nCS && nWE) ? (~stor[A]) : 4'b1111;")


def replace_once(text, old, new):
    if text.count(old) != 1:
        raise ValueError('RTL repair anchor changed: '+old)
    return text.replace(old,new)


def repair_mic_decode(text):
    # MIC04 E62 is a 74S260: NOR of the five positive input signals.
    return replace_once(text,
        'assign smdr_dec_h = ~(~msrc_mi_l & ~latched_msrc_h[3] & ~latched_msrc_h[0] & \n                                       ~latched_bus_h[3]  & ~latched_bus_h[1] );',
        'assign smdr_dec_h = ~(msrc_mi_l | latched_msrc_h[3] | latched_msrc_h[0] | latched_bus_h[3] | latched_bus_h[1]);')


def repair_tb_muxes(text):
    # MIC16 E18/E39/E60/E80 route the selected group's DATA, not parity;
    # E100/E101/E120 select AC3..0 (stored bits8..5), valid is PAD08.
    text=replace_once(text,'tb_hit_h[1] ?  t1_par_out_h : t0_tb_data_h',
                      'tb_hit_h[1] ? t1_tb_data_h : t0_tb_data_h')
    text=replace_once(text,'pte_check_l ? _tb_out_mux[8:4] : pad_h[7:4]',
                      'pte_check_l ? _tb_out_mux[8:5] : pad_h[7:4]')
    return replace_once(text,'pte_check_l ? tb_val_h : pad_h[8:5]',
                        'pte_check_l ? tb_val_h : pad_h[8]')


def repair_mdr_datapath(text):
    # DC607 pp.217-218 Table4 and p.221: disabled PA driver forces MA;
    # enabled driver uses the AMUX selection, including DBUS for TB writes.
    for old,new in [("3'b0  : pamux_h", "3'b100  : pamux_h"),
                    ("3'b1  : pamux_h", "3'b101  : pamux_h"),
                    ("3'b10  : pamux_h", "3'b110  : pamux_h"),
                    ("3'b11  : pamux_h", "3'b111  : pamux_h"),
                    ("3'b1zz  : pamux_h", "3'b0zz  : pamux_h")]:
        text=replace_once(text,old,new)
    # DC607 p.216: SNAPSHOT CMI L high makes the receive latch transparent;
    # asserting it low freezes the CMI value (CMK asserts on falling B CLK L).
    text=replace_once(text,'`LATCH_N( snapshot_cmi_l, cmi_h, cmi_data_h )',
                      '`LATCH_P( snapshot_cmi_l, cmi_h, cmi_data_h )')
    # DC607 p.221: upper XB byte drives except during unrotated XB->DBUS.
    # The upstream enable is correct, but the output ternary reverses it.
    text=replace_once(text,"xb_drv_h  ? {1'b1, xb_data_h[0]} : xb_data_h[1:0]",
                      "xb_drv_h ? xb_data_h[1:0] : {1'b1, xb_data_h[0]}")
    # DC607 p.215 CACHE BUS carries WDR independently of CMI CBUS.
    text=replace_once(text,'ca_drv_h  ? cbus_h', 'ca_drv_h  ? wdr_h')
    # DC607 p.218 Table6: XB clocks only with CLK SEL=10.
    text=replace_once(text,'xbs_xb0_en_h = ~xbs_h;', 'xbs_xb0_en_h = cs_xb_en_h & ~xbs_h;')
    text=replace_once(text,'xbs_xb1_en_h =  xbs_h;', 'xbs_xb1_en_h = cs_xb_en_h & xbs_h;')
    # DC607 p.221 lists the same CLK SEL code for ZERO MDR and SOURCE WDR.
    # DC626 p.34 specifies CLK MDR for WCTRL 27 but not 26; DC627 routes
    # both orders to DBUS ROT nonzero. Thus ZERO MDR has CLK SEL=01 while
    # SOURCE WDR has CLK SEL=00. ECKAC 007 tests the distinction directly.
    text=replace_once(text,"wire zero_mdr_h     = (ds_h == 2'b11) & (dr_h != 2'b0) & (cs_h == 2'b0);",
                      "wire zero_mdr_h     = (ds_h == 2'b11) & (dr_h != 2'b0) & (cs_h == 2'b1);")
    text=replace_once(text,'always @ ( dr_h or read_2nd_ref_h or cs_mdr_en_h ) begin','always @* begin')
    return text


def repair_prk_prefetch(text):
    # Preserve the phase-two IRD request across SAC's IR rollback. The
    # DC628 vector latch must still see the second XB until rising B CLK L.
    text=replace_once(text,"wire ld_osr_h = ~ld_osr_l;", """wire live_osr_h = ~ld_osr_l;
    reg sampled_osr_h = 1'b0;
    `FF_N( b_clk_l, live_osr_h, sampled_osr_h )
    wire ld_osr_h = live_osr_h | (ird1_h & ~phase_1_h & sampled_osr_h);""")
    # DC624 p.277 specifies no power-on clear for MDR LDD. The original
    # maintenance monitor assumes previously valid MDR data when it writes
    # MDR directly with MEMSCR disabled. Model the unreset flip-flop's
    # valid starting state; every actual read order still invalidates it.
    text=replace_once(text,"reg mdr_ldd_h = 1'b0;", "reg mdr_ldd_h = 1'b1;")
    # DC624 p.277: a read cycle (LATCHED BUS 3 L) invalidates MDR LDD.
    text=replace_once(text,'_mld_k_h = bus_cyc_dec_h & latched_bus_h[3] & d_clk_en_h;',
                      '_mld_k_h = bus_cyc_dec_h & ~latched_bus_h[3] & d_clk_en_h;')
    # DC624 p.277: SOURCE TB DATA selects MMUX only with CYC IN PROG L.
    text=replace_once(text,"( cyc_in_prog_h & prefetch_l & msrc_h == 5'h1F)",
                      "( ~cyc_in_prog_h & prefetch_l & msrc_h == 5'h1F)")
    # DC624 pp.278-279: independent XB1/XB0 reset inputs, B CLK L
    # rising edge for XB SEL, and PREFETCH CYC L in PREFETCH REQ.
    text=replace_once(text,'reset_xb0_ldd_h & ~reset_xb0_ldd_h',
                      'reset_xb1_ldd_h & ~reset_xb0_ldd_h')
    text=replace_once(text,'`JKFF_P( b_clk_h, _xbs_j_h, reset_xb0_ldd_h, xb_sel_h )',
                      '`JKFF_P( b_clk_l, _xbs_j_h, reset_xb0_ldd_h, xb_sel_h )')
    text=replace_once(text,'( prefetch_cyc_h | aborted_cyc_h ));',
                      '( ~prefetch_cyc_h | aborted_cyc_h ));')
    text=replace_once(text,'( ena_msrc_add_h | msrc_h[1] )',
                      '( ena_msrc_add_h & msrc_h[1] )')
    # DC624 p.283: XB SEL selects the refill buffer. The in-use pins
    # select the opposite (older) buffer unless both buffers are required.
    text=replace_once(text,
        "(bytes_req_1_h | bytes_req_0_h ) & _xb1_sel_h);",
        "(bytes_req_1_h | bytes_req_0_h ) & (both_xbs_req_h | ~xb_sel_h));")
    text=replace_once(text,
        "(bytes_req_1_h | bytes_req_0_h ) & _xb0_sel_h);",
        "(bytes_req_1_h | bytes_req_0_h ) & (both_xbs_req_h | xb_sel_h));")
    # DC624 pp.273-274: crossing is a sum of three products; PC CLK REQ
    # samples on the falling edge, before MA selection at the rising edge.
    text=replace_once(text,
        '( xb_pc_h[1] | bytes_req_1_h  & bytes_req_0_h ) &  \n        ( xb_pc_h[0] | bytes_req_1_h  & bytes_req_0_h ) &\n        ( &xb_pc_h[1:0] | bytes_req_1_h );',
        '(xb_pc_h[1] & bytes_req_1_h & bytes_req_0_h) |\n        (xb_pc_h[0] & bytes_req_1_h & bytes_req_0_h) |\n        (&xb_pc_h & bytes_req_1_h);')
    text=replace_once(text,'`JKFF_P( b_clk_l, _pcr_j, _pcr_k, pc_clk_req_h )',
                      '`JKFF_N( b_clk_l, _pcr_j, _pcr_k, pc_clk_req_h )')
    # DC624 pp.279-280: two OR groups in LATCH MA J; its delayed
    # FF receives the positive latch state, not the active-low output pin.
    text=replace_once(text,'( ~inval_check_h & inval_write_h)',
                      '( ~inval_check_h | inval_write_h)')
    text=replace_once(text,'( add_reg_ena_h & ~cyc_in_prog_h)',
                      '( add_reg_ena_h | ~cyc_in_prog_h)')
    text = replace_once(text,'`FF_P( b_clk_l, latch_ma_l, latch_ma_del_h )',
                        '`FF_P( b_clk_l, latch_ma_h, latch_ma_del_h )')
    # Match the FPGA request-spacing qualification in cycseq.vh when
    # latching an address for a new memory request. Otherwise a retiring
    # prefetch can lock the next PC even while ADD REG ENA is inhibited.
    # DC624 pp.279-280, DC609 p.20. On the sampled FPGA clock a PA
    # operation sourcing ADD can first assert J at the very edge where
    # K retires it. Suppress that late acquisition, preserving release
    # of an existing hold and the independent UTRAP and MEM REQ terms.
    return replace_once(text,'((pa_bus_req_h & prefetch_l) | mem_req_h );',
                        '((pa_bus_req_h & prefetch_l & ~m_clk_en_h) | (mem_req_h & status_valid_l) );')


def repair_ccs_rom_select(text):
    # EK-KA750-TD-002 Fig.2-27 (p.2-51): only six 1K ROM banks.
    # A PCS redirect overrides the high bank bits. Do not drive the
    # following NEXT from a CCS row aliased underneath the patch bank.
    text=replace_once(text,'hi_next_ff_d_h = ~&cs_addr_h[12:11];',
                      'hi_next_ff_d_h = ~cs_addr_h[13] & ~&cs_addr_h[12:11];')
    # All 80 open-collector data outputs release outside 0000..17FF.
    return replace_once(text,
        "assign cs_q_h = cs_addr_rom_h[13] ? 80'hFFFFFFFFFF : stor[cs_addr_rom_h[12:0]];",
        "assign cs_q_h = (cs_addr_rom_h[13] || (&cs_addr_rom_h[12:11])) ? {80{1'b1}} : stor[cs_addr_rom_h[12:0]];")


def repair_cla_carries(text):
    # DC612 pp.110/112 Table 2: binary order 0..7; BCD order
    # (least significant first) 6,7,4,5,2,3,0,1.
    start=text.index('    wire [8:0] cbus_h;')
    end=text.index('    //TODO-FPA:',start)
    return text[:start]+"""    wire [8:0] binary_carry, decimal_carry;
    assign binary_carry[0] = ~ci_l;
    assign decimal_carry[0] = ~ci_l;
    genvar digit;
    generate for(digit=0;digit<8;digit=digit+1) begin: carries
        localparam integer BCD_SLICE = 6 - (digit/2)*2 + (digit%2);
        assign binary_carry[digit+1] = gin_h[digit] | (pin_h[digit] & binary_carry[digit]);
        assign decimal_carry[digit+1] = gin_h[BCD_SLICE] | (pin_h[BCD_SLICE] & decimal_carry[digit]);
        assign co_l[BCD_SLICE] = ~(bcd_l ? binary_carry[BCD_SLICE] : decimal_carry[digit]);
    end endgenerate
    assign bin8_l = bcd_l ? ~binary_carry[8] : 1'b1;
    assign bcd8_l = bcd_l ? 1'b1 : ~decimal_carry[8];
    assign c_h = |(~co_l) | ~bin8_l | ~bcd8_l;

"""+text[end:]


def repair_add_incrementer(text):
    # DC609 pp.19/21: low byte PC+4 ignores ICI; upper bytes PC+carry.
    # Both incrementer carry pins are active low. Adder G excludes CI.
    text=replace_once(text,"assign inc_q_h = pc_q_h + {3'b0, ~ici_l} + {1'b0, ~id_h, 2'b0};",
                      "assign inc_q_h = pc_q_h + (id_h ? {7'b0,~ici_l} : 8'd4);")
    text=replace_once(text,'assign ico_l = id_h ? (&pc_q_h & ~ici_l) : &pc_q_h[7:2];',
                      'assign ico_l = ~(id_h ? (&pc_q_h & ~ici_l) : &pc_q_h[7:2]);')
    for name in ('cg1_h','cg2_h'):
        text,count=re.subn(r'assign '+name+r' = adder_q_h\[8\] \| &adder_q_h\[7:0\];',
                           'assign '+name+" = ({1'b0,amux_h} + {1'b0,bmux_h}) >= 9'h0ff;",text)
        if count!=1:raise ValueError('ADD carry anchor changed')
    return text


def repair_phb(text):
    # DC629 pp.257-260: flags use GS=5, PSL uses GS=7, PSW GS=4.
    text=replace_once(text,'dec_wr_sflags_h = gd_sam_h == `GS_WRITE_STEPC',
                      'dec_wr_sflags_h = gd_sam_h == `GS_WRITE_SFLAGS')
    text=replace_once(text,'dec_wr_psl_h    = gd_sam_h == `GS_WRITE_PSL',
                      "dec_wr_psl_h    = gd_sam_h == 3'h7")
    text=replace_once(text,'dec_wr_psw_h    = gd_sam_h == `GS_WRITE_PSW',
                      "dec_wr_psw_h    = gd_sam_h == 3'h4")
    # DC629 pp.257–258: BUT IRD1/IRD1TEST clears flags and step counter
    # on an enabled D clock. Other simultaneous micro-order sources OR.
    text=replace_once(text,"wire dec_sc_clr_h = 1'b0;",
        "wire dec_sc_clr_h = ibut_l && (but_h==6'h04 || but_h==6'h05);")
    text=replace_once(text,
        'wire [5:0] sf_d_h = dec_wr_sflags_h ? _wbus_5_0_h : (sf_q_h | sf_s_h) & ~sf_c_h;',
        "wire [5:0] sf_d_h = dec_sc_clr_h ? 6'b0 : dec_wr_sflags_h ?\n"
        "        (_wbus_5_0_h | sf_s_h) : (sf_q_h | sf_s_h) & ~sf_c_h;")
    text=replace_once(text,'    wire [4:0] sc_dec_h;', '')
    text=replace_once(text,"    assign sc_d_h   = dec_sc_d_h ? sc_dec_h : sc_ld_h;\n    assign sc_dec_h = dec_sc_d4_h ? (sc_q_h - 5'h4) : (sc_q_h - 5'h1);",
        "    assign sc_d_h = dec_sc_clr_h ? 5'b0 :\n"
        "        ((dec_sc_d1_h ? (sc_q_h - 5'd1) : 5'b0) |\n"
        "         (dec_sc_d4_h ? (sc_q_h - 5'd4) : 5'b0) |\n"
        "         (dec_wr_stepc_h ? _wbus_5_0_h[4:0] : 5'b0) | sc_ld_h);")
    text=replace_once(text,"casez( { dec_wr_stepc_h, misc_ctl_h } )\n            6'b1zzzzz: sc_ld_h <= _wbus_5_0_h[4:0];", 'case (misc_ctl_h)')
    for value in ('14','15','16','17'):
        text=replace_once(text,f"6'h{value}    : sc_ld_h",f"5'h{value}    : sc_ld_h")
    # The WBUS outputs are combinational functions of stored flags/counter.
    text=replace_once(text,'always @ ( dec_rd_pslsc_h or dec_rd_pslsf_h )','always @*')
    # DC629 pp.259,263: the T bit is written only on an enabled D clock
    # and drives WBUS bit 4 on GS2 (ordinary PSL readback).
    text=replace_once(text,'assign psl_ld_en_h  = dec_wr_psl_h;',
                      'assign psl_ld_en_h  = dec_wr_psl_h & d_clk_en_h;')
    text=replace_once(text,'assign psw_ld_en_h = psl_ld_en_h | dec_wr_psw_h;',
                      'assign psw_ld_en_h  = psl_ld_en_h | (dec_wr_psw_h & d_clk_en_h);')
    text=replace_once(text,"2'b0   : wbus_5_0_out_h <= 6'b111111;",
                      "2'b0   : wbus_5_0_out_h <= dec_rd_psl_h ? {1'b1,psl_t_h,4'hf} : 6'b111111;")
    # DC629 pp.259–260: TP may load from T on instruction service, from
    # WBUS on a PSL write, or clear on MISC 12. Simultaneous sources OR.
    text=replace_once(text,'`FF_EN_P( mclk_l, psl_ld_en_h, _wbus_31_30_h[30], psl_tm_h )',
        """reg but_service_h=0;
    `FF_P(mclk_l, ~ld_ir_l, but_service_h)
    wire tp_from_t_h=but_service_h & do_service_l;
    wire tp_enable_h=tp_from_t_h | psl_ld_en_h | (d_clk_en_h & dec_clr_tp_h & ~but_service_h);
    wire tp_data_h=(tp_from_t_h & psl_t_h) | (psl_ld_en_h & _wbus_31_30_h[30]);
    `FF_EN_P(mclk_l, tp_enable_h, tp_data_h, psl_tm_h)""")
    # FPD responds to MISC 1C/1D as well as the enabled PSL write.
    text=replace_once(text,'`FF_EN_P( mclk_l, psl_ld_en_h, _wbus_27_h       , psl_fpd_h )',
        """wire fpd_enable_h=d_clk_en_h & (dec_wr_psl_h | dec_clr_fpd_h | dec_set_fpd_h);
    wire fpd_data_h=(dec_wr_psl_h & _wbus_27_h) | dec_set_fpd_h;
    `FF_EN_P(mclk_l, fpd_enable_h, fpd_data_h, psl_fpd_h)""")
    # DC629 p.260 first-IRDX state, p.265 sections2.2.17/18.
    controls="""    reg first_irdx_h;
    wire first_irdx_enable_h=d_clk_en_h && ibut_l &&
        (but_h==4 || but_h==5 || but_h==1);
    `FF_EN_P(mclk_l,first_irdx_enable_h,but_h==1,first_irdx_h)
    reg [1:0] operand_control_h;
    always @* begin
        operand_control_h=0;
        if(!dis_cs_addr_h) begin
            if(ibut_l && but_h==6'h19) operand_control_h=3;
            else if(ibut_l && but_h==6'h18)
                operand_control_h=psl_cm_h || ld_osr_l ? 2 : 3;
            else if(ibut_l && psl_cm_h &&
                    (but_h==4 || but_h==5)) operand_control_h=1;
            else if(ibut_l && psl_cm_h && but_h==1 && !first_irdx_h)
                operand_control_h=2;
            else if(!psl_cm_h && !ld_osr_l &&
                    (!ibut_l || but_h!=5)) operand_control_h=1;
        end
    end
    assign ird_add_ctl=operand_control_h;
    assign ird_ldrnum_h = !ld_osr_l || (d_clk_en_h &&
        (misc_ctl_h==5'h11 || (ibut_l && but_h==1 &&
         psl_cm_h && !first_irdx_h)));
"""
    text=replace_once(text,
        'assign ird_ldrnum_h = (~ld_osr_l) | misc_ctl_h == 5\'h11; //TODO: IRD Stuff',
        controls)
    return text


def repair_alp_shift(text):
    # DC608 p.63: right shift receives pin3; left shift receives pin0.
    return replace_once(text,'assign a_sio_l3_in_h = ~a_si0_l;',
                         'assign a_sio_l3_in_h = ~a_si3_l;')


def repair_alp_carry_flags(text):
    # DC608 Table 2 p.67; quasi-BCD add Tables 3/4 pp.68/69.
    # Keep the raw arithmetic network; derive pad flags from its X/Z terms.
    flags="""    wire binary_propagate = &aluX_l;
    wire binary_generate = aluZ_h[3] | (aluX_l[3] & aluZ_h[2]) |
        (&aluX_l[3:2] & aluZ_h[1]) | (&aluX_l[3:1] & aluZ_h[0]);
    reg [15:0] bcd_propagate_row, bcd_generate_row;
    always @* begin
        case(amux_h)
            0: begin bcd_propagate_row=16'haa00; bcd_generate_row=16'hfc00;end
            1: begin bcd_propagate_row=16'h5500; bcd_generate_row=16'hfe00;end
            2: begin bcd_propagate_row=16'haa80; bcd_generate_row=16'hff00;end
            3: begin bcd_propagate_row=16'h5540; bcd_generate_row=16'hff80;end
            4: begin bcd_propagate_row=16'haaa0; bcd_generate_row=16'hcfc0;end
            5: begin bcd_propagate_row=16'h5550; bcd_generate_row=16'hefe0;end
            6: begin bcd_propagate_row=16'haaa8; bcd_generate_row=16'hfff0;end
            7: begin bcd_propagate_row=16'h5554; bcd_generate_row=16'hfff8;end
            8,10,14: begin bcd_propagate_row=16'haaaa; bcd_generate_row=16'hfffc;end
            9,11,15: begin bcd_propagate_row=16'h5555; bcd_generate_row=16'hfffe;end
            12: begin bcd_propagate_row=16'haaaa; bcd_generate_row=16'hffcf;end
            13: begin bcd_propagate_row=16'h5555; bcd_generate_row=16'hffef;end
            default: begin bcd_propagate_row=16'hxxxx; bcd_generate_row=16'hxxxx;end
        endcase
        // Rows 10,11,14,15 generate for every B value.
        if(amux_h==10 || amux_h==11 || amux_h==14 || amux_h==15)
            bcd_generate_row=16'hffff;
    end
    wire decimal_add = !bcd_op_l && bcd_add_h;
    wire pad_propagate = decimal_add ? bcd_propagate_row[bmux_h] : binary_propagate;
    wire pad_generate = decimal_add ? bcd_generate_row[bmux_h] : binary_generate;
"""
    for name,value in [('p_out_ctl','carry_in_h'),('p_out_in1',"1'b1"),('p_out_in2','pad_propagate'),
                       ('g_out_ctl',"1'b1"),('g_out_in1',"1'b1"),('g_out_in2','pad_generate')]:
        text,count=re.subn(r'assign '+name+r' =[^;]+;', 'assign '+name+' = '+value+';',text)
        if count!=1:raise ValueError('ALP carry flag anchor changed: '+name)
    return text.replace('/* Propagate output */', flags+'\n/* Propagate output */')


def repair_alk_control(text):
    # DC615 pp.42/49: only MULFAST/DIVFAST loop cycles double QD clocks.
    text=replace_once(text,'input [9:0] alpctl_h,','input [9:0] alpctl_h,\n    input long_lit_l,')
    pattern=r'assign muldiv_fast_l =[^;]+;'
    text,count=re.subn(pattern,"assign muldiv_fast_l = ~(long_lit_l & loop_flag_h &\n        (alpctl_h[9:6]==4'h9) & alpctl_h[5] & alpctl_h[3] &\n        ~alpctl_h[1] & (alpctl_h[2] ^ alpctl_h[0]));",text)
    if count!=1:raise ValueError('ALK fast decode anchor changed')
    # DC615 LLIT L preserves ALKC/ALUSO and clears LOOP. Literal data
    # cannot look like a multiply/divide operation or LOOP readback.
    text=replace_once(text,'~(alu_0xxx_l & alu_x0xx_l &', '~(long_lit_l & alu_0xxx_l & alu_x0xx_l &')
    text=replace_once(text,'(alu_0xxx_l & &( {alpctl_h[9:6], alpctl_h[3]}',
                      '(long_lit_l & alu_0xxx_l & &( {alpctl_h[9:6], alpctl_h[3]}')
    return text


def repair_alk_q_size(text):
    # DC615 Q SIO word boundary is DSIZE=01, not longword DSIZE=10.
    for name in ('q_shl16_en_l','q_shr16_en_l'):
        import re
        pattern=r'(wire '+name+r'[^;]+)2\'b10'
        text,count=re.subn(pattern,lambda m:m[1]+"2'b01",text)
        if count!=1:raise ValueError('ALK Q size anchor changed')
    return text


def repair_alk_long_literal(text):
    # DC615 LLIT L pin description: OPCODE<6,5,4,1,0> is 01100,
    # both shift buses and WBUS drivers release, and CARRY OUT L is low.
    # Literal bits that alias ALPCTL must never update Q or D.
    pin_drivers = []
    for pin, width, inactive in (
        ('alk_op_64_h', '[6:4] ', "3'b011"),
        ('alk_op_10_h', '[1:0] ', "2'b00"),
        ('a_si0_l', '', "1'b1"),
        ('a_si31_l', '', "1'b1"),
        ('q_si0_l', '', "1'b1"),
        ('q_si7_l', '', "1'b1"),
        ('q_si15_l', '', "1'b1"),
        ('q_si31_l', '', "1'b1"),
        ('cout_l', '', "1'b0"),
        ('wbus_h_out', '[31:30] ', "2'b11"),
    ):
        text,count=re.subn(r'(\.[a-z0-9_]+\s*\(\s*)'+pin+r'(\s*\))',
                          lambda match:match[1]+'decoded_'+pin+match[2],text)
        if count!=1:raise ValueError('ALK LLIT pin anchor changed: '+pin)
        pin_drivers.append(f'wire {width}decoded_{pin};')
        pin_drivers.append(f'assign {pin} = llit_l ? decoded_{pin} : {inactive};')
    return replace_once(text,'wire c32_in_h','\n\t'.join(pin_drivers+['wire c32_in_h']))


def recovered_definitions():
    # Numeric encodings come from DEC's recovered machine definition, not guesses.
    definition = (ROOT / 'comet-microcode/DEFIN.MIC').read_text()
    fields = {'MSRC': ['TEMP.R', 'TEMP.R+1', 'MDR', 'WDR', 'PSHSUB', 'PSHADD',
                      'WBUS_RNUM', 'XB.PC_PC+I', 'MA', 'PCBACK', 'PC', 'VA',
                      'READRBS', 'RNUM_WBUS', 'WB_RBSP', 'TB'],
              'RSRC': ['LONLIT', 'ZERO', 'ZERO.CLRRBSP']}
    result = '\n// Recovered from pinned CMT098 DEFIN.MIC; see docs/rtl-build.md.\n'
    for field, names in fields.items():
        section = definition.split(field + '/=<', 1)[1].split('.TOC', 1)[0]
        for name in names:
            value = re.search(r'^\s*' + re.escape(name) + r'=([0-9A-F]+)\b', section, re.M)
            if not value:
                raise ValueError('Missing definition: ' + field + '/' + name)
            macro = name.replace('.','_').replace('+1','_P1').replace('+I','_I')
            result += f"`define UC_{field}_{macro} {5 if field == 'MSRC' else 6}'h{value[1]}\n"
    return result


def prepare(model):
    config = json.loads((ROOT / 'profiles' / (model + '.json')).read_text())
    target = ROOT / 'build' / model / 'rtl'
    if target.exists():
        shutil.rmtree(target)
    shutil.copytree(ROOT / config['source'], target, ignore=shutil.ignore_patterns('.git'))
    for path in (target / 'src').rglob('*.v'):
        text = normalize_literals(path.read_text())
        if path.name == 'aludp.v' and path.parent.name == 'dpm':
            # DPM10 DC612 C H feeds the DPM BUT/BCDCHK selector.
            text=replace_once(text,'wire non_bcd_h;', '')
            text=replace_once(text,'output [3:0]      wmuxz_h',
                              'output non_bcd_h,\n    output [3:0]      wmuxz_h')
        if path.name == 'dpath.v' and path.parent.name == 'dpm':
            text=replace_once(text,'wire non_bcd_h;', '')
            text=replace_once(text,'aludp alps(',
                              'wire non_bcd_h;\n    aludp alps(\n        .non_bcd_h(non_bcd_h),')
            text=replace_once(text,'input             sac_reset_h,',
                              'input             sac_reset_h,\n    input proc_init_l,')
            text=replace_once(text,'dc610_ccc dc610_ccc_instance (',
                              'dc610_ccc dc610_ccc_instance (\n        .proc_init_l(proc_init_l),')
            text = repair_dpm_parity(text)
            # DPM10 CCC WBUS pins and DPM18 IR bus are physical connections.
            text=replace_once(text,'wbus_h_in & _alu_wbus_h & _spa_wbus_h & _but_wbus_h;',
                'wbus_h_in & _alu_wbus_h & _spa_wbus_h & _but_wbus_h & _ccc_wbus_h;')
            text=replace_once(text,'wbus_h_out = _alu_wbus_h & _spa_wbus_h & _but_wbus_h;',
                'wbus_h_out = _alu_wbus_h & _spa_wbus_h & _but_wbus_h & _ccc_wbus_h;')
            text=replace_once(text,'.ir_h(8\'h0),', '.ir_h(ccc_instruction_h),')
            text=replace_once(text,'input proc_init_l,','input proc_init_l, output [7:0] fp_opcode, input fp_z_l, input fp_v_l,')
            text=replace_once(text,".fpa_z_l(1'b1)",".fpa_z_l(fp_z_l)")
            text=replace_once(text,".fpa_v_l(1'b1)",".fpa_v_l(fp_v_l)")
            text=replace_once(text,'msid msid_instance (',
                '''wire [7:0] instruction_h;
    assign fp_opcode=instruction_h;
    // MP01024 DPM10 E13 74LS374: IRD bus is registered on BUF M CLK L
    // before it reaches CCC. Direct wiring exposes the next opcode too soon.
    wire [7:0] ccc_instruction_h;
    ka750_ccc_ir_buffer E13(.m_clk_l(buf_m_clk_l),.ir_h(instruction_h),.q_h(ccc_instruction_h));
    msid msid_instance (
        .ir_h(instruction_h),''')
            # DPM13 E92 TOK pin 5 drives DPM16/SAC timer-service input.
            # The upstream internal net has no driver; expose this missing chip
            # contribution so the system's functional TOK can supply it.
            text = replace_once(text, 'input             con_halt_l,',
                                'input             con_halt_l,\n    input timer_service_h,')
            text = replace_once(text, 'wire tmr_svc_h;',
                                'wire tmr_svc_h = timer_service_h;')
        if path.name in ('dpath.v', 'msid.v') and path.parent.name == 'dpm':
            text = repair_destination_inhibit_port(text)
        if path.name in ('rom_82S137.v','rom_82S185.v'):
            # DPM18/19 PROM dumps describe pin values, not inverted SRAM data.
            text=replace_once(text,'CE ? (~stor[A])', 'CE ? stor[A]')
        if path.name == 'microdec.v':
            # DPM19 data-size mux is combinational, including DSIZE latch changes.
            text=replace_once(text,'always @ ( dtype_h or disp_isize_h or dsize_sel_h )','always @*')
            # CMT098 DEFIN: WCTRL=2F is MDR<-ZEXT(OSR), CCBR=BRATST.
            # DPM20 E13 is a decode PROM; the upstream case omitted this row.
            text=replace_once(text,"9'b000000zzz  : cc_rom_q_h", "9'b101111zzz  : cc_rom_q_h <= 4'h1; // MDR_OSR, BRATST\n            9'b000000zzz  : cc_rom_q_h")
            # CC is independently encoded in DEFIN.MIC bits32:31. E13's
            # general CC rows apply to WCTRL actions such as WDR<-WB (2E),
            # not just WCTRL values matching the upstream zzz01z pattern.
            for cc_bits in ('00','01','10','11'):
                text=replace_once(text,"9'bzzz01z"+cc_bits+"0", "9'bzzzzzz"+cc_bits+"0")
        if path.name == 'alp.v':
            # DC608 p.64: extended M is selected only with MB EXTEND EN L low.
            text=replace_once(text,'.ext_ena_h  ( mbxe_l     )', '.ext_ena_h  ( ~mbxe_l    )')
        if path.name == 'ccc.v':
            # DC610 pp.92–93: ARITH TRAP is sticky, samples the input to
            # PSL V at rising D CLK L, and clears at PROC INIT or ATCR read.
            text=replace_once(text,'input b_clk_l,','input b_clk_l,\n        input proc_init_l,')
            text=replace_once(text,"assign arith_trap_l  = 1'b1;",
                              "reg arith_trap_h = 1'b0;\n    assign arith_trap_l = ~arith_trap_h;")
            text=replace_once(text,'trap_cc_ctrl_h & atcr_h[1]',
                              'trap_cc_ctrl_h & cc_d_h[1]')
            text=replace_once(text,'(psl_fid_h[0] & dv_op_h) | ( psl_fid_h[1] & iv_op_h )',
                              '(psl_fid_h[2] & dv_op_h) | ( psl_fid_h[0] & iv_op_h )')
            # ECKAB 09C reads ATCR after a mixture of decimal and integer
            # operations. Masked integer overflow must preserve the DV code.
            text=replace_once(text,'( iv_op_h | dv_op_h ) & ~comp_h;',
                '((psl_fid_h[0] & iv_op_h) | (psl_fid_h[2] & dv_op_h)) & ~comp_h;')
            text=replace_once(text,'endmodule',
                'wire arith_clear_h = ~proc_init_l | (~d_clk_l & ccm_atcr_rd_h);\n'
                '    `FF_RESET_P(d_clk_l, arith_clear_h, (arith_trap_h | set_arith_trap), arith_trap_h)\nendmodule')
            # DC610 p.94: ALU STATE clocks only for CC CTRL 5,6,7;
            # all other cycles retain it. CTRL 4 sources those stored bits.
            # CMT098 DEFIN ALUS_DSDZ stores the decimal sign and zero.
            # ECKAB 09D, fiche 4 D16, also identifies 5 as a negative sign.
            text=replace_once(text,"wbus_h[3:0] == 4'h3 | wbus_h[3:0] == 4'h9",
                "wbus_h[3:0] == 4'h3 | wbus_h[3:0] == 4'h5 | wbus_h[3:0] == 4'h9")
            text=replace_once(text,"4'h5: alu_state_h <= { alus_5_1_h, 1'bx };",
                "4'h5: alu_state_h <= {alus_5_1_h, dz_psw_h[2]};")
            text=replace_once(text,"4'h6: alu_state_h <= { 2'bxx };",
                "4'h6: alu_state_h <= {dz_psw_h[3] ^ dz_psw_h[1], dz_psw_h[2]};")
            text=replace_once(text,'default: alu_state_h <= 2\'bxx;',
                'default: alu_state_h <= alu_state_h;')
            text=replace_once(text,'{alu_state_h[1], dz_psw_h[3] & dz_psw_h[1]}',
                '{alu_state_h[1], dz_psw_h[3] ^ dz_psw_h[1]}')
            text=replace_once(text,"4'b1: ccbr_h <= 2'bxx; //",
                "4'b0001: ccbr_h <= {1'b0,branch_true_h}; // DC610 pp.93–94")
            text=replace_once(text,'assign wbus_out_h[3:0] = wmux_h;',
                '''assign wbus_out_h[3:0] = wmux_h;
    assign wbus_out_h[4] = 1'b1;
    always @* begin
        `include "ccc_native_ops.vh"
    end''')
            text=replace_once(text,'always @ ( cc_ctrl_h or dz_psw_h or alu_state_h )','always @*')
            text=replace_once(text,'wire alus_5_1_h',"`include \"ccc_branch.vh\"\n    wire alus_5_1_h")
            text=replace_once(text,'always @ ( cmux_sel_h )','always @*')
            text=replace_once(text,'always @ ( wmux_sel_h )','always @*')
        if path.name == 'msid.v':
            # DPM19 E31 decodes latched byte size for BUT/CM.ODD.ADD.
            text=replace_once(text,'wire [1:0] dsize_lat_l;',
                              "wire [1:0] dsize_lat_l;\n    assign dsize_latch_byte_l = |dsize_lat_h;")
            text=replace_once(text,'output [3:0] cc_ctrl_h,','output [3:0] cc_ctrl_h,\n    output [7:0] ir_h,')
            text=replace_once(text,'wire [7:0] ir_h;', '')
            text=replace_once(text,'_cs_addr_but_l   & _cs_addr_ird_l;',
                              '_cs_addr_but_l   & _cs_addr_ird_l & _cs_addr_sac_l;')
            text=replace_once(text,"assign _cs_addr_sac_l[5:4] = 2'b11;",
                              "assign _cs_addr_sac_l[5:3] = 3'b111;")
        if path.name == 'msq.v':
            # DC621 p.254 Table2 and CMT098 CHARTS: microtrap 20-2F, service 10-17,
            # interrupts 38-3F. UBI/MIC/SAC supply the low vector bits.
            for old,new in [("6'b10000","6'h20"),("6'b1000","6'h10"),("6'b11100","6'h30")]:
                text=replace_once(text,old,new)
            # DC621 pp.252-253: IRD1TST (BUT 5) loads OSR but follows NEXT.
            # Only IRD1 (BUT 4) or terminal IRDX may select the IRD ROM.
            text=replace_once(text,'dec_ird1_h  = but_ird1_h | but_ird1tst_h;',
                              'dec_ird1_h  = but_ird1_h;')
        if path.name == 'cmk.v':
            # DC623 p.124: the counter counts in binary with LOCK set.
            # Otherwise each tick sets the next bit without clearing the
            # lower bits. The full counter wraps and idle clears it when
            # its low bit is already clear.
            text=replace_once(text,"timeout_counter_h = 8'h11;",
                              "timeout_counter_h = 8'h00;")
            text=replace_once(text,
                "`FF_EN_P( timeout_clk_h, timeout_en_h, timeout_counter_h + 8'h1, timeout_counter_h )",
                """wire [7:0] timeout_increment_h = timeout_counter_h + 8'h01;
    wire [7:0] timeout_next_h =
        (&timeout_counter_h || (!timeout_en_h && !timeout_counter_h[0])) ? 8'h00 :
        !timeout_en_h ? timeout_counter_h :
        (lock_h | read_lock_inhibit_h) ? timeout_increment_h : timeout_counter_h | timeout_increment_h;
    `FF_P( timeout_clk_h, timeout_next_h, timeout_counter_h )""")
            # A pending CMI request retains its function while microcode
            # loops on other bus fields waiting for the locked bus.
            text=replace_once(text,
                'lock_set_h & latched_bus_h == `UC_BUS_READ_MOD_LCK;',
                'lock_set_h & cmi_function_h[27:25] == `CMI_FUNC_RD_LOCK;')
            # DC623 p.120: address/function outputs use functions captured
            # during ADD REG ENA, not the next live microinstruction.
            text=replace_once(text,'assign cmi_out_h[31:28] = ena_func_h ? cmi_d_h[31:28]',
                'reg [31:25] cmi_function_h;\n    `LATCH_P(add_reg_ena_h, cmi_d_h, cmi_function_h)\n    assign cmi_out_h[31:28] = ena_func_h ? cmi_function_h[31:28]')
            text=replace_once(text,'assign cmi_out_h[27:25] = ena_func_h ? cmi_d_h[27:25]',
                'assign cmi_out_h[27:25] = ena_func_h ? cmi_function_h[27:25]')
            text=replace_once(text,'always @ ( latched_bus_h ) begin\n        casez( latched_bus_h )',
                'always @* begin\n        casez( latched_bus_h )')
            # DC623 pp.120-121: write masks depend on latched D-SIZE;
            # reads use all remaining lanes. The upstream base mask was unused.
            text=replace_once(text,"wire [3:0] cmi_31_28_rw_h = 4'b1111 << mad_h;",
                'wire [3:0] cmi_31_28_rw_h = cmi_bm_base_h << mad_h;')
            # DC623 pp.124/127-128: realize the specified rising-edge status
            # FF as a low-phase master and high-phase slave. During low phase
            # master=D; during high phase master=Q. Thus master|Q implements
            # (B_CLK_H & D)|Q without a simulator-created clear pulse.
            text=replace_once(text,
                '`FF_P( b_clk_l, _sv_d_h, status_valid_h )\n    assign status_valid_l = ~( b_clk_h & _sv_d_h | status_valid_h );',
                'reg status_master_h=0;\n    `LATCH_N(b_clk_l, _sv_d_h, status_master_h)\n    `LATCH_P(b_clk_l, status_master_h, status_valid_h)\n    assign status_valid_l = ~(status_master_h | status_valid_h);')
        if path.name == 'mic.v':
            # ENC0 carries the probe branch result as well as encoded
            # faults. Connect the real DC625 requests separately so
            # the FPGA does not feed UTRAP back into its own decoder.
            text=replace_once(text,'wire [2:0] enc_utrap_l;',
                              'wire [2:0] enc_utrap_l;\n    wire acv_bus_fault_h, acv_always_fault_h;')
            wiring = ('.enc_utrap_l(enc_utrap_l),\n'
                      '        .acv_bus_fault_h(acv_bus_fault_h),\n'
                      '        .acv_always_fault_h(acv_always_fault_h),')
            if text.count('.enc_utrap_l(enc_utrap_l),') != 2:
                raise ValueError('Unexpected ACV/UTR trap wiring')
            text=text.replace('.enc_utrap_l(enc_utrap_l),',wiring)
            # MP01024 MIC04 E65 pins 4/5: INSTR FETCH H NAND M CLK ENABLE H.
            text=replace_once(text,'~(dpm_instr_fetch_h & mclk_ena_l )',
                              '~(dpm_instr_fetch_h & ~mclk_ena_l )')
            # MIC18 E1 is a 74S27 NOR. UBI03 E17 retains the inhibit
            # from an I/O operand address until the next instruction fetch.
            text=replace_once(text,'dpm_instr_fetch_h &  add_reg_ena_l & io_address_l',
                              '~(dpm_instr_fetch_h | add_reg_ena_l | io_address_l)')
            # MIC CMK corrected-data interrupt is a UBI INT input on the
            # backplane. Export the existing driven net at the board boundary.
            text=replace_once(text,'output        wr_bus_err_int_l);',
                'output        wr_bus_err_int_l,\n    output        corr_data_int_l);')
            text=replace_once(text,'    wire        corr_data_int_l;','')
            # MIC18 E22 pin10 is DPM17 M CLK ENABLE H, unlike E22 pin5's
            # separate MIC05 M CLK ENA L input. Using the inverted net here
            # prevents E25 from latching a microtrap while memory stalls M CLK.
            text=replace_once(text,'wire _e22_8_l = mclk_ena_l | utrap_l;',
                'wire _e22_8_l = dpm_m_clk_en_h | utrap_l;')
            # E4B has no clocked data updates: its asynchronous preset remains
            # effective when the dominant B-clock clear is released. The macro
            # listens only to assertion edges and misses this level condition.
            text=replace_once(text,
                "`FF_PRESET_RESET_EN_P( _nc_l, status_valid_h, b_clk_h , 1'b0, 1'b0, e4b_q_h )",
                "always @(status_valid_h or b_clk_h)\n        if(b_clk_h) e4b_q_h <= 0;\n        else if(status_valid_h) e4b_q_h <= 1;")
        if path.name == 'acv.v':
            text=replace_once(text,'output reg [2:0] enc_utrap_l,',
                              'output reg [2:0] enc_utrap_l,\n'
                              '    output acv_bus_fault_h, acv_always_fault_h,')
            text=replace_once(text,'wire notrap_eut0_l =',
                              'assign acv_bus_fault_h = |utrap_encbus_h;\n'
                              '    assign acv_always_fault_h = |utrap_encbus_h[6:5];\n'
                              '    wire notrap_eut0_l =')
            # DC625 section 3.3: a PTE access check validates the
            # protection code in the supplied PTE, even without a TB hit.
            text=replace_once(text,'tb_valid_h & pte_access_check_h;',
                              '~acv_h & (tb_valid_h | pte_access_check_h);')
            # ECKAC 06B/7-8 requires ENC0 low to branch on vector 7.
            # The DC625 prose lists probes in both write-trap decodes.
            # Giving them the regular write encoding would drive ENC0 high.
            write_trap=text.index('wire write_xpage_utrap_h =')
            cross_page=text.index('wire eop_h =',write_trap)
            text=text[:write_trap]+"""wire write_xpage_utrap_h = cross_page_h & (
        latched_bus_h == `UC_BUS_WRITE | latched_bus_h == `UC_BUS_WRITE_NOREG);

    """+text[cross_page:]
            # A probe with translation disabled advances on vector F
            # even at an unaligned address (ECKAC 06B/9-10).
            text=replace_once(text,
                'wire unaligned_data_utrap_h = unal_d_h & unaligned_data_en_h;',
                'wire unaligned_data_utrap_h = unal_d_h & unaligned_data_en_h &\n'
                '        (~access_probe_h | mme_h);')
        if path.name == 'utr.v':
            # DC628 p.382: CS parity and FPA reserved operands bypass
            # BUS UTRAP ENA. All other genuine ACV faults require it.
            text=replace_once(text,'input [2:0] enc_utrap_l,',
                              'input [2:0] enc_utrap_l,\n'
                              '    input acv_bus_fault_h, acv_always_fault_h,')
            text=replace_once(text,
                "assign enc_utrap_h = \n        ( &(~enc_utrap_l[2:1]) ) |\n        bus_utrap_ena_h & ( enc_utrap_l == 3'b0);",
                'assign enc_utrap_h = acv_always_fault_h | (bus_utrap_ena_h & acv_bus_fault_h);')
            # DC628 pp.387–388: acknowledge a write error in phase 2,
            # then clear the request in phase 1 only after acknowledgment.
            text=replace_once(text,'_wes_r_h = write_bus_err_h & ~phase_1_h & ~b_clk_l;',
                              '_wes_r_h = ~write_bus_err_h & ~b_clk_l;')
            text=replace_once(text,'( write_err_set_h | phase_1_h )',
                              '( write_err_set_h & phase_1_h )')
            # DC628 pp.387,397-398. Keep the destination-inhibit class
            # with the selected microvector while LATCHED UTRAP holds it.
            # The live encoder can become idle as the address bus releases.
            text=replace_once(text,'assign gen_dest_inh_l = ~( utrap_pend_h &',
                """wire inhibit_class_h = |utrap_pri_enc_h[`UTR_UNALIGN_DATA_WU:1];
    reg vector_inhibit_h = 1'b0;
    `LATCH_P( _uvec_en_h, inhibit_class_h, vector_inhibit_h )
    assign gen_dest_inh_l = ~( utrap_pend_h &""")
            text=replace_once(text,'( utr_trap_pri_h <= `UTR_UNALIGN_DATA_WU)',
                              '(latched_utrap_h ? vector_inhibit_h : inhibit_class_h)')
            # DC628 pp.394 and 396: each XB contributes its own status;
            # the two terms are ORed for either MSRC or BUT XB selection.
            old='( xb1_utrap_h & ~xb1_status_h[1] + xb0_utrap_h & ~xb1_status_h[1] )'
            if text.count(old)!=2:
                raise ValueError('UTR XB bus-error decode anchors changed')
            text=text.replace(old,'((xb1_utrap_h & ~xb1_status_h[1]) | (xb0_utrap_h & ~xb0_status_h[1]))')
            # DC628 STAT is transparent during STATUS VAL. Its decoded
            # asynchronous error presets must see the current status, not
            # the previous host-clock sample at the start of a completion.
            text=replace_once(text,"reg [1:0] stat_h = 2'b0;",
                              "reg [1:0] stat_hold_h = 2'b0;\n    wire [1:0] stat_h = status_val_h ? status_h : stat_hold_h;")
            text=replace_once(text,'`LATCH_P( status_val_h, status_h, stat_h )',
                              '`LATCH_P( status_val_h, status_h, stat_hold_h )')
            # DC628 pp.391–392 and 397: BUT XB exceptions form the
            # lowest four inputs of the same priority encoder. Ignore
            # lower-priority requests even when they arrive together.
            for priority in (19, 20, 21):
                # normalize_literals has already stripped leading zeroes.
                low = '1' + '0' * (priority - 1) + ": utr_trap_pri_h"
                text = replace_once(text, "22'b" + low, "22'b" + 'z' * (22 - priority) + low)
            # DC628 pp.385–389: LOST ERROR requires an already registered
            # bus error and a new SET pulse. Keep the prior B-clock state
            # across an entire SET pulse when FPGA memory stretches STATUS VAL.
            text=replace_once(text,
                'wire _le_s_h = bus_error_set_h & ( set_non_exist_h | set_uncorr_h | set_corr_data_h );',
                'wire bus_error_detected_h = set_non_exist_h | set_uncorr_h | set_corr_data_h;\n'
                "    reg previous_bus_error_h = 1'b0;\n"
                '    `LATCH_N( bus_error_detected_h, bus_error_set_h, previous_bus_error_h )\n'
                '    wire _le_s_h = previous_bus_error_h & bus_error_detected_h;')
            # DC628 p.383 defines separate HIT 1 and HIT 0 latches. The
            # upstream one-bit D input silently discarded the group 1 bit.
            text=replace_once(text,'wire _h_d_h = tb_hit_h | ~{2{tb_parity_ena_h}};',
                'wire [1:0] _h_d_h = {tb_hit_h[1] | ~tb_parity_ena_h, tb_hit_h[0] & tb_parity_ena_h};')
            # DC628 p.383: "+" is Boolean OR. A write can miss both
            # tags while the unselected/default TB entry has M clear.
            text=replace_once(text,"+ (hit_h == 2'b0));","| (hit_h == 2'b0));")
            # DC628 p.386: direct tag parity is qualified by EXAM TB ERR,
            # as is direct data parity, rather than by memory completion.
            text=replace_once(text,'(tag_1_perr_h & status_val_h )',
                              '(tag_1_perr_h & exam_tb_err_h )')
            text=replace_once(text,'(tag_0_perr_h & status_val_h )',
                              '(tag_0_perr_h & exam_tb_err_h )')
            # UVERFY.MIC MV.TB.GRP0.PARITY expects the actual parity error
            # and summary bits to latch for a single corrupted TB group.
            # DC628 pp.388,390 give the multiple-hit preset and the parity
            # register's summary-bit clear, but omit the parity preset path.
            text=replace_once(text,'( &hit_h & exam_tb_err_h );',
                '( &hit_h & exam_tb_err_h ) | set_tag_1_perr_h | set_tag_0_perr_h |\n'
                '        set_data_1_perr_h | set_data_0_perr_h;')
            # DC628 pp.388,390: S/C address and reference-cache-only are
            # B-clock-qualified latches; processor initialize clears last hit.
            text=replace_once(text, '`FF_EN_P( b_clk_l, _sca_e_h, wbus_h, sc_add_h ) // was latch',
                '`LATCH_P( (~b_clk_l & _sca_e_h), wbus_h, sc_add_h )')
            text=replace_once(text, '`LATCH_P( exam_tb_err_h, _lrh_d_h, last_ref_hit_h )',
                "`LATCH_P( (proc_init_h | exam_tb_err_h), (proc_init_h ? 1'b0 : _lrh_d_h), last_ref_hit_h )")
            text=replace_once(text, '`FF_RESET_EN_P( b_clk_l, proc_init_h, _rco_e_h, wbus_h[24], disable_cmi_reg_h )',
                "`LATCH_P( (proc_init_h | (~b_clk_l & _rco_e_h)), (proc_init_h ? 1'b0 : wbus_h[24]), disable_cmi_reg_h )")
            # DC628 p.381: either microtrap or PTE/probe enables high bits.
            text=replace_once(text,'utrap_h & pte_check_or_probe_h;',
                'utrap_h | pte_check_or_probe_h;')
            # DC628 p.387 explicitly clocks ADD REG ENA DEL on falling B CLK L.
            # The upstream FF_RESET_N macro incorrectly uses posedge; scope
            # this repair to the documented UTR state, not every macro user.
            text=replace_once(text,
                '`FF_RESET_N( b_clk_l, _ared_r_h, _ared_d_h, add_reg_ena_del_h )',
                'always @(negedge b_clk_l or posedge _ared_r_h)\n        if(_ared_r_h) add_reg_ena_del_h <= 0;\n        else add_reg_ena_del_h <= _ared_d_h;')
            # DC628 pp.396-397: independent output enables for bits 3, 2
            # and 1:0. Upstream drives the entire four-bit port twice, with
            # two-bit disabled values zero-extending onto the upper pins.
            text=replace_once(text,
                "assign micro_vector_out_h = ena_uvctr_hi_h ? mvec_d_h  : 2'b11;\n    assign micro_vector_out_h = ena_uvctr_h    ? uvector_h : 2'b11;",
                "assign micro_vector_out_h[3] = ena_uvctr_hi_h ? mvec_d_h[3] : 1'b1;\n    assign micro_vector_out_h[2] = (ena_uvctr_hi_h & do_srvc_l) ? mvec_d_h[2] : 1'b1;\n    assign micro_vector_out_h[1:0] = ena_uvctr_h ? uvector_h[1:0] : 2'b11;")
        if path.name in ('cak.v', 'cmk.v', 'prk.v'):
            # DC624/DC627/DC623 BUS CYC DEC reads DST RMODE as well as BUS.
            bus='bus_h' if path.name=='cak.v' else 'latched_bus_h'
            text=replace_once(text,f'always @ ( {bus} ) begin',
                              f'always @ ( {bus} or dst_rmode_h ) begin')
        if path.name == 'cak.v':
            # DC627 pp.81-82: S/C address, cache group disable and write
            # cache only are latches. The cache error register is edge triggered.
            text=replace_once(text, '`FF_EN_P( b_clk_l, _scar_w_h, wbus_h, sc_add_h ) // Was LATCH!',
                '`LATCH_P( (~b_clk_l & _scar_w_h), wbus_h, sc_add_h )')
            text=replace_once(text, '`FF_RESET_SZ_EN_P(4, b_clk_l, proc_init_h, _cgdr_w_h, wbus_h, cache_ctl_h )',
                "`LATCH_P( (proc_init_h | (~b_clk_l & _cgdr_w_h)), (proc_init_h ? 4'b0 : wbus_h), cache_ctl_h )")
            text=replace_once(text, '`FF_RESET_EN_P( b_clk_l, proc_init_h, _wcor_w_h, wbus_h[24], wr_cache_only_h )',
                "`LATCH_P( (proc_init_h | (~b_clk_l & _wcor_w_h)), (proc_init_h ? 1'b0 : wbus_h[24]), wr_cache_only_h )")
            # DC627 LATCHED READ ROT is set by READ ROT DEC, D CLK ENABLE
            # and B CLK H. Later microorders cannot clear it before status.
            text=replace_once(text,
                'always @ ( posedge status_val_h or posedge _d_clk_h )//TODO\n'
                '        if ( status_val_h )\n'
                "            latched_read_rot_h <= 1'b0;\n"
                '        else\n'
                '            latched_read_rot_h <= read_rot_dec_h;',
                '`RSFF((read_rot_dec_h & _d_clk_h), status_val_h, latched_read_rot_h)')
            # DC627 p.83: K = INVAL CHECK L + ENA ALLOCATE L.
            text = replace_once(text,'inval_check_l   & ~ena_allocate_h', 'inval_check_l | ~ena_allocate_h')
            # cycseq.vh already owns this exact FF. INVAL CHECK L is the
            # complement alias of INVAL CHECK H, so the two reset terms are
            # identical. Keeping both creates multiple procedural drivers.
            text = replace_once(text,
                '`FF_RESET_P( b_clk_l, inval_check_l, inval_check_h, inval_write_h )',
                '// INVAL WRITE FF is owned by cycseq.vh (same pins/equation).')
        if path.name == 'prk.v':
            text = repair_prk_prefetch(text)
        if path.name == 'mdr.v':
            text = repair_mdr_datapath(text)
        if path.name == 'tlb.v':
            text = repair_tb_muxes(text)
        if path.name == 'mic.v':
            text = repair_mic_decode(text)
            # MIC MDP drives all32 CMI data pins; CMK contributes only31:25.
            # Resolve the separate drivers once, with all25 lower CMK pins
            # released. Upstream bypasses the resolver and leaves MDP open.
            text=replace_once(text,
                '.cmi_data_out_h(cmi_data_out_h),',
                '.cmi_data_out_h(_mdp_cmi_h),')
            text=replace_once(text,
                "_mdp_cmi_h & { _cmk_cmi_h, 25'h1FFFFF }",
                "_mdp_cmi_h & { _cmk_cmi_h, {25{1'b1}} }")
        if path.name == 'ccs.v':
            text = repair_ccs_rom_select(text)
        if path.name == 'add.v':
            text = repair_add_incrementer(text)
            # DC609 p.20: MA tracks in the high phase, holding the value at
            # the previous falling edge when LATCH MA is sampled low.
            text=replace_once(text,'lma_h = lma_reg_h & ~b_clk_l;',
                              'lma_h = lma_reg_h & b_clk_l;')
        if path.name == 'cla.v':
            text = repair_cla_carries(text)
        if path.name == 'but.v':
            # DPM16 E57 (74S04) inverts IR0 H into E66 input D5.
            text=replace_once(text,'ir_h[0]         , fp_start_h[0]',
                              '~ir_h[0]        , fp_start_h[0]')
        if path.name == 'phb.v':
            text = repair_phb(text)
        if path.name == 'alp.v':
            text = repair_alp_shift(text)
        if path.name == 'alpaludp.v':
            text = repair_alp_carry_flags(text)
        if path.name == 'alpaluctl.v':
            text = replace_once(text,'(~bcd_op_l) & ~alu_h[2]', '(~bcd_op_l) & alu_h[2]')
        if path.name == 'alp.v':
            text = replace_once(text,'`NAND( { ~p_in_l, p_out_ctl } ) &\n\t\t`NAND( { ~g_in_l, g_out_ctl } )', '(~p_in_l & carry_in_h) | ~g_in_l')
        if path.name == 'alkctldec.v':
            text = repair_alk_control(text)
        if path.name == 'alkdec.v':
            text = replace_once(text,'alkctldec ctldec(', 'alkctldec ctldec(\n        .long_lit_l(long_lit_l),')
        if path.name == 'alk.v':
            # DC615 chart 4, p.54: under SHIFT, a right ALU shift feeds
            # ASIO 00 into Q right. An ALU left shift instead feeds zero.
            text = replace_once(text, '.alu_shr_op_h(alu_shl_op_h)',
                                '.alu_shr_op_h(alu_shr_op_h)')
            text = repair_alk_long_literal(text)
        if path.name == 'alkqsio.v':
            text = repair_alk_q_size(text)
        if path.name == 'alkaludec.v':
            # DC615 pp.42–43: SUB is 00xx or 1100 with LLIT inactive.
            # ADD (01xx) and SUB must select opposite ALKC carry polarities.
            text,count = re.subn(r'wire\s+sub_op_l\s*=.*?;',
                                "wire sub_op_l = ~(long_lit_l & ((alu_h[3:2]==2'b00) | (alu_h==4'b1100)));",
                                text,flags=re.S)
            if count!=1:raise ValueError('ALK subtract decode anchor changed')
        if path.name == 'alkasio.v':
            # DC615 p.46: a right shift receives the bit shifted out at
            # ASIO 00 L, and a left shift receives it at ASIO 31 L.
            text = replace_once(text, 'alu_sout_shr_h  = ~alu_sio31_in_l;',
                                'alu_sout_shr_h  = ~alu_sio0_in_l;')
            text = replace_once(text, 'alu_sout_shl_h  = ~alu_sio0_in_l;',
                                'alu_sout_shl_h  = ~alu_sio31_in_l;')
        if path.name == 'alkmdsm.v':
            # DC615 p.44: TOG is loaded during multiply/divide operations,
            # including the setup cycle at which LOOP is initially clear.
            text = replace_once(text, 'wire togf_preset_h = div_loop_cycle_l & mul_loop_cycle_l;',
                                'wire togf_preset_h = ~is_mul_div_h;')
        if path.name == 'ram_16x4.v':
            text = repair_scratchpad_ram(text)
        if path.name == 'spa.v':
            text = repair_spa_wbus(text)
        if path.name == 'sparbsp.v':
            text = repair_spa_pointer(text)
        if path.name == 'sparbsarray.v':
            text = repair_spa_stack(text)
        if path.name == 'srk.v':
            # DC614 Table 3 p.325: the second group of eight rotator
            # codes repeats the BCD and ASCII sign status decode.
            text=replace_once(text,"6'b0101zz: sta_h <= asciisign_h;",
                "6'b0101zz: sta_h <= asciisign_h;\n            6'b0110zz: sta_h <= bcdsign_h;\n            6'b0111zz: sta_h <= asciisign_h;")
            # DC614 Tables 3 and 4 (pp.324,326): field crosses a
            # longword only when the full sum of PL<4:0> and SL exceeds
            # 32. Preserve its seventh bit for the 63+31 boundary.
            text=replace_once(text,"wire [5:0] vield_add_h = {1'b0, pl_q[4:0]}+sl_q;",
                "wire [6:0] vield_add_h = {2'b0, pl_q[4:0]}+{1'b0,sl_q};")
            text=replace_once(text,"vield_add_h >= 6'd32", "vield_add_h > 7'd32")
            # DC614 p.317: only PL/SL readback drives SBUS; otherwise
            # the SRK releases the bus even before either latch is used.
            text = replace_once(text, 'output reg [7:0] sbus_out_h',
                                'output [7:0] sbus_out_h')
            text,count = re.subn(r'always @ \( dec_sl_sb or dec_pl_sb or pl_q or sl_q \) begin.*?endcase\s*end',
                                "assign sbus_out_h = dec_sl_sb ? {2'b0,sl_q} :\n        dec_pl_sb ? {2'b0,pl_q} : 8'hff;",text,flags=re.S)
            if count!=1:raise ValueError('SRK readback driver anchor changed')
            # CPU TD Table 2-55 (p.2-236): ASL.R.P uses -(PL).
            text,count = re.subn(r'(`UC_ROT_ASL_R_P\s*:[^;]*?)pl_plus_sl_h\[4:0\]',r'\g<1>pl_q[4:0]',text)
            if count!=1:raise ValueError('SRK ASL.R.P position anchor changed')
            # DC614 p.320: PL<-MSS rotates the most significant nonzero
            # byte to SBUS<7:0>; SHF POS = M,N,0,0,0.
            text,count = re.subn(r"(`UC_ROT_PL_MSS\s*:[^;]*?)3'b0, plmss_43_h",
                                r"\g<1>plmss_43_h, 3'b000",text)
            if count!=1:raise ValueError('SRK PL<-MSS byte rotation anchor changed')
        if path.name == 'srm.v':
            text = repair_srm_functions(text)
        if path.name == 'adk.v':
            # DC626 pp.31,33: the S/C address and saved-mode registers
            # are transparent while B CLK H qualifies their write enables.
            text = replace_once(text, '`FF_EN_P( b_clk_l, _scar_w_h, wbus_h, sc_add_h ) // Was LATCH!',
                                '`LATCH_P( (~b_clk_l & _scar_w_h), wbus_h, sc_add_h )')
            text = replace_once(text, '`FF_RESET_EN_P( b_clk_l, proc_init_h, _smr3_w_h, _smr_d_h[3], saved_mode_h[3] )',
                                "`LATCH_P( (proc_init_h | (~b_clk_l & _smr3_w_h)), (proc_init_h ? 1'b0 : _smr_d_h[3]), saved_mode_h[3] )")
            text = replace_once(text, '`FF_RESET_EN_P( b_clk_l, proc_init_h, _smr20_w_h, _smr_d_h[2:0], saved_mode_h[2:0] )',
                                "`LATCH_P( (proc_init_h | (~b_clk_l & _smr20_w_h)), (proc_init_h ? 3'b0 : _smr_d_h[2:0]), saved_mode_h[2:0] )")
        if path.name == 'alpaludec.v':
            text = repair_alp_bcd_bypass(text)
        if path.name == 'sac.v':
            text = repair_sac_clock_control(text)
            text = repair_sac_ird_counter(text)
            text = repair_sac_service_vectors(text)
        if '/mic/' in path.as_posix() or path.name in ['ccs.v', 'sac.v']:
            text = hoist_declarations(text)
        path.write_text(text)
    defs = target / 'inc/ucodedef.vh'
    defs.write_text(defs.read_text() + recovered_definitions())
    # These drivers are combinational, including at time zero. An explicit
    # event list can leave a constant-disabled driver at zero in two-state
    # simulation, incorrectly pulling WBUS low instead of releasing it.
    macros=target/'inc/chipmacros.vh'
    text=macros.read_text();old='always @ ( Data or Oe ) begin'
    if text.count(old)!=2:raise ValueError('Tristate/open-drain sensitivity anchors changed')
    macros.write_text(text.replace(old,'always_comb begin'))
    # CAK's alias must follow the declaration supplied by the recovered header.
    cak = target / 'src/mic/cak/cak.v'
    text = cak.read_text()
    text = text.replace('    assign inval_check_l = ~inval_check_h;', '')
    text = text.replace('`include "cycseq.vh"', '`include "cycseq.vh"\n    assign inval_check_l = ~inval_check_h;')
    cak.write_text(text)
    shutil.copytree(ROOT / config['overlay'], target, dirs_exist_ok=True)
    from ird_proms import install as install_ird_proms
    install_ird_proms(target)
    return target, config


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    parser.add_argument('--model', choices=[p.stem for p in (ROOT/'profiles').glob('*.json')], default='ka750')
    args = parser.parse_args()
    target, config = prepare(args.model)
    print(target)
    for issue in config['experimental']:
        print('EXPERIMENTAL: ' + issue)
