// DEC L0001 FPA01-21. PROM contents are external. Datapath
// conditions from the remaining gate arrays enter at sheet pins.
module ka750_fp_control(
    input wire clk, b_fall, d_clk_enable, mem_stall,
    input wire [3:0] cs_fpa,
    input wire [7:0] xbuf,
    input wire mseq_init_l, ird1, utrap_l, m_clk_enable,
    input wire expor, fault,
    input wire [9:0] exbus,
    input wire [63:0] csbus,
    input wire multiply_start, multiply_single,
    output wire multiply_busy, multiply_valid,
    output wire [111:0] fraction_product,
    output wire [63:0] multiply_result,
    output wire multiply_reserved, multiply_underflow, multiply_overflow,
    output wire [7:0] mier,
    input wire [63:0] nsbus,
    input wire [31:0] mbus_l,
    input wire [5:0] cs_wctrl,
    input wire [2:0] wctrl_data,
    input wire [3:0] fcs_sticky_l,
    input wire sbrom_l,
    output wire [8:0] sticky_addr,
    output wire sticky_l, m_clk_l_rise,
    output wire [7:0] wctrl_addr,
    output wire wr_fpaena_l, ldpsl_l, rftc_l, fp_res_op_l,
    output wire [63:0] bbus,
    output wire wr_dis_dirty0_l, sext_l,
    output wire [4:0] nop_unpack,
    output wire [6:4] lit_frac_l,
    output wire [15:8] emod_frac_l,
    input wire fpa_z_l,
    input wire [66:0] abus,
    output wire [63:0] fpbus,
    output wire [7:0] c_l, ic_l,
    output wire bt, fs, fov, done_next_l, clean_fov_l,
    input wire sync_phase1, latched_mbus15_l,
    input wire ageb, sge64_l, csl64,
    input wire [5:0] fqa_shift,
    input wire [3:0] pack_data, norm0, norm1,
    input wire [15:7] wbus,
    input wire [3:1] sign_data,
    input wire [5:0] ird_l, opcode_data,
    input wire [7:0] butctrl,
    input wire [79:0] store_data,
    input wire fpa_ucode_dis_l,
    output wire [8:0] opcode_addr,
    output wire opcode_enable, fp_clk_l_rise,
    output wire [5:0] opcode,
    output wire [7:0] sign_addr, ird_addr,
    output wire ird_enable,
    output wire [4:0] butctrl_addr,
    output wire [8:0] store_addr,
    output wire [79:0] uword,
    output wire [7:0] order_l,
    output wire cpu_rd_fpa, ustart, fpa_stall_l, ctr_cout,
    output wire [63:0] ppr,
    output wire bbus_oe, sll, fqa_en_and_ageb,
    output wire [8:0] pack_addr,
    output wire [10:0] norm_addr,
    output wire [7:0] lit_mbus_l, norm_count,
    output wire [5:0] shift_count,
    output wire [2:0] fqa_bsel, bleg,
    output wire [1:0] fqa_asel, aleg, amux,
    output wire [4:0] unpack,
    output wire fqa_oen, bz, shiftb, cs_left64,
    output wire lda_l, ldx_l, ldb_l, bmux, fex_cin_l, decrement_cin,
    output wire ffadif, wbus15_oe, signa, signb, signx, exa_eq_z, exb_eq_z, res_op
);
    wire [7:0] csbus_hi=csbus[63:56], csbus_lo=csbus[7:0];
    wire exbus9=exbus[9], csbus63=csbus_hi[7], nsbus63=nsbus[63];
    wire [7:0] mbus_exp_l=mbus_l[14:7];
    wire [5:3] mbus_lit_l=mbus_l[5:3];
    ka750_fp_bus buses(.add_sub(uword[47]),.wr_wbus(uword[55]),.ld_emod(uword[56]),
        .unpack_ctl(uword[61:57]),.coarse(shift_count[5:2]),.*);
    wire [7:0] p_l, g_l, ip_l;
    ka750_fp_multiplier multiplier(.ldppr(uword[24]), .ppoen(bbus_oe), .*);
    ka750_fp_multiply_result result(.*);
    wire [66:0] fraction_a = multiply_busy && bbus_oe ?
                             {11'b0,fraction_product[111:56]} : abus;
    ka750_fp_fraction fraction(.abus(fraction_a), .fine(shift_count[1:0]), .*);
    ka750_fp_carry carries(.fpbus_hi(fpbus[63:55]), .add_sub(uword[47]), .ir02(opcode[1]),
        .bcompl(uword[34]), .alu_cin(uword[33]), .*);
    ka750_fp_product products(.nsbus(nsbus[63:8]),.ldppr(uword[24]),.ppoen(uword[23]),.*);
    ka750_fp_align align(
        .rom9(uword[79:72]), .rom8(uword[71:64]), .rom7_hi(uword[63:62]),
        .rom6(uword[55:48]), .rom5(uword[47:40]), .rom4(uword[39:32]),
        .cpu_wr_sll(!order_l[2]), .cpu_wr_dot_l(order_l[3]), .div_op(opcode[3]), .*);
    ka750_fp_sequencer sequencer(.exa_eq_z_l(!exa_eq_z), .*);
    ka750_fp_sign signs(.sign_control(uword[53:48]), .*);
endmodule
