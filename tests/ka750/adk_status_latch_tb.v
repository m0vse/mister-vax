`timescale 1ns/1ps
`include "ucodedef.vh"

module adk_status_latch_tb;
    reg b_clk_l=1, d_clk_enable=1, phase_1=1;
    reg [5:0] wctrl=0;
    reg [3:0] wbus=0;
    wire [3:0] readback;
    dc626_adk dut(.b_clk_l(b_clk_l),.m_clk_en_h(1'b0),.d_clk_en_h(d_clk_enable),
        .lbus_h(4'h7),.bus_4_h(1'b0),.wctrl_h(wctrl),.dst_rmode_h(1'b0),
        .mmux_sel_s1_h(1'b0),.phase_1_h(phase_1),.prefetch_l(1'b1),.psl_cm_h(1'b0),
        .snapshot_cmi_l(1'b1),.status_valid_l(1'b1),.rtut_dinh_l(1'b1),
        .write_vect_occ_l(1'b1),.tb_hit_h(2'b00),.wbus_h(wbus),.wbus_out_h(readback));
    initial begin
        // DC626 p.31: address latch follows WBUS while B CLK H and D enable.
        wctrl=`UC_WCTRL_MEMSCAR_WB;wbus=1;#1;b_clk_l=0;#1;
        if(dut.sc_add_h!==1)$fatal(1,"S/C address failed to follow WBUS");
        wbus=2;#1;if(dut.sc_add_h!==2)$fatal(1,"S/C address latch closed early");
        wbus=1;#1;b_clk_l=1;#1;wbus=3;#1;
        if(dut.sc_add_h!==1)$fatal(1,"S/C address did not retain its value");
        // DC626 p.33: saved-mode bits are also transparent in their B-clock window.
        wctrl=`UC_WCTRL_MEMSCR_WB;wbus=4'ha;#1;b_clk_l=0;#1;
        if(dut.saved_mode_h!==4'ha)$fatal(1,"Saved mode did not accept the first pattern");
        wbus=4'h5;#1;if(dut.saved_mode_h!==4'h5)$fatal(1,"Saved-mode latch closed early");
        b_clk_l=1;#1;wbus=4'h3;#1;
        if(dut.saved_mode_h!==4'h5)$fatal(1,"Saved-mode latch did not retain the value");
        d_clk_enable=0;b_clk_l=0;#1;
        if(dut.saved_mode_h!==4'h5)$fatal(1,"Saved mode changed while the D clock was inhibited");
        b_clk_l=1;phase_1=0;wctrl=`UC_WCTRL_MEMSCR;#1;
        if(readback!==4'h5)$fatal(1,"Saved-mode readback differs from the retained pattern");
        $display("PASS: DC626 S/C address and saved-mode latch transparency, hold and readback");$finish;
    end
endmodule
