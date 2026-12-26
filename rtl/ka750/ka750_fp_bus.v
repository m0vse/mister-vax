// L0001 FPA01-05 and FPA21. External DC637 sticky outputs and
// DC643 FAULT enter at the sheet pins. No FPA PRESENT assertion.
module ka750_fp_bus(
    input wire clk, b_fall, m_clk_enable,
    input wire [5:0] cs_wctrl,
    input wire [2:0] wctrl_data,
    input wire cpu_rd_fpa, fault, res_op, exa_eq_z, exb_eq_z, add_sub,
    input wire wr_wbus, sll, ld_emod,
    input wire [4:0] unpack_ctl,
    input wire [31:0] mbus_l,
    input wire [63:0] ppr, nsbus,
    input wire bbus_oe,
    input wire [7:0] csbus_lo,
    input wire [5:2] coarse,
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
    output wire [15:8] emod_frac_l
);
    // E50, E5 and E6. A7 and A6 are grounded. WCTRL and CS FPA
    // share the local M CLK L edge.
    reg [5:0] wctrl;
    assign m_clk_l_rise = b_fall && m_clk_enable;
    always @(posedge clk)
        if (m_clk_l_rise) wctrl <= cs_wctrl;
    assign wctrl_addr = {2'b0,wctrl};
    assign {wr_fpaena_l,ldpsl_l,rftc_l} = wctrl_data;
    assign fp_res_op_l = !(cpu_rd_fpa && (res_op || fault));

    // FPA01 E43 gates the interface write and the dirty-zero path.
    // E66 selects zero on D00/10/20 and E65's correction on D30.
    assign wr_dis_dirty0_l = !((wr_wbus && !cpu_rd_fpa) || (add_sub && exb_eq_z));
    assign nop_unpack = wr_dis_dirty0_l ? unpack_ctl : {4'b0,add_sub && exa_eq_z};
    assign lit_frac_l = sll ? mbus_l[2:0] : mbus_l[6:4]; // E136
    wire [3:0] sext_inputs = {1'b1,mbus_l[7],mbus_l[15],mbus_l[31]};
    assign sext_l = sext_inputs[{unpack_ctl[4],unpack_ctl[0]}]; // E142 D03 open
    assign emod_frac_l = ld_emod ? mbus_l[7:0] : mbus_l[15:8]; // FPA02 E135/137

    // FPA03 E9 and E143 share the pulled-up sticky line with all
    // four shifter slices. FPA04/05 drive the BBUS when PPR is off.
    assign sticky_addr = {coarse,~|csbus_lo[7:4],csbus_lo[3:0]};
    assign sticky_l = sbrom_l && (&fcs_sticky_l);
    assign bbus = bbus_oe ? ppr : nsbus;
endmodule
