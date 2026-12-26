// DEC L0001 FPA16-FPA20. PROM contents are external. Datapath
// conditions not yet produced by the sign circuit enter at sheet pins.
module ka750_fp_control(
    input wire clk, b_fall, m_clk_l_rise, d_clk_enable, mem_stall,
    input wire [3:0] cs_fpa,
    input wire [7:0] xbuf,
    input wire mseq_init_l, ird1, utrap_l, m_clk_enable,
    input wire expor, exbus9, csbus63, fault, nsbus63,
    input wire done_next_l, fpa_z_l, clean_fov_l,
    input wire sync_phase1, latched_mbus15_l, sll,
    input wire [7:0] mbus_exp_l,
    input wire [15:7] wbus,
    input wire fs, fda_gen_and_ageb, wr_dis_dirty0_l,
    input wire [3:1] sign_data,
    input wire [5:0] ird_l, opcode_data,
    input wire [7:0] butctrl,
    input wire [79:0] store_data,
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
    output wire ffadif, wbus15_oe, signa, signb, signx, exa_eq_z, exb_eq_z, res_op
);
    ka750_fp_sequencer sequencer(.exa_eq_z_l(!exa_eq_z), .*);
    ka750_fp_sign signs(.sign_control(uword[53:48]), .*);
endmodule
