`timescale 1ns/1ps
`include "ucodedef.vh"

// CAK DC627 pp.81-82 and UTR DC628 pp.388,390.
module cak_status_register_tb;
    reg b_clk_l=1, init=0;
    reg [5:0] wctrl=0;
    reg [3:0] wbus=0;
    dc627_cak dut(.b_clk_l(b_clk_l),.d_clk_en_h(1'b1),.m_clk_en_h(1'b0),
        .wctrl_h(wctrl),.wbus_h(wbus),.bus_h(5'h07));
    initial begin
        force dut.proc_init_h=init;
        wctrl=`UC_WCTRL_MEMSCAR_WB; wbus=4; #1; b_clk_l=0; #1;
        if(dut.sc_add_h!==4)$fatal(1,"CAK address did not follow bus");
        wbus=6; #1;
        if(dut.sc_add_h!==6)$fatal(1,"CAK address latch closed early");
        b_clk_l=1; #1; wctrl=`UC_WCTRL_MEMSCR_WB; wbus=4'ha; #1;
        b_clk_l=0; #1;
        if(dut.cache_ctl_h!==4'ha)$fatal(1,"CAK cache group latch did not follow bus");
        wbus=4'h5; #1;
        if(dut.cache_ctl_h!==4'h5)$fatal(1,"CAK cache group latch closed early");
        b_clk_l=1; #1; init=1; #1;
        if(dut.cache_ctl_h!==0)$fatal(1,"CAK cache group reset failed");
        $display("PASS: CAK S/C address and cache group latch"); $finish;
    end
endmodule

module utr_status_register_tb;
    reg b_clk_l=1, init_l=1, exam=0;
    reg [1:0] hit=0;
    reg [2:0] wctrl=0;
    reg [3:0] wbus=0;
    dc628_utr dut(.b_clk_l(b_clk_l),.d_clk_ena_h(1'b1),.proc_init_l(init_l),
        .wctrl_h(wctrl),.wctrl_hhlxxx_l(1'b0),.wbus_h(wbus));
    initial begin
        force dut.exam_tb_err_h=exam;
        force dut.hit_h=hit;
        exam=1; hit=2'b01; #1; exam=0; #1;
        if(dut.last_ref_hit_h!==1)$fatal(1,"UTR last hit did not latch");
        init_l=0; #1;
        if(dut.last_ref_hit_h!==0)$fatal(1,"UTR processor initialize did not clear last hit");
        exam=1; #1;
        if(dut.last_ref_hit_h!==0)$fatal(1,"UTR processor initialize did not dominate hit capture");
        exam=0; init_l=1; #1;
        wctrl=4; wbus=8; #1; b_clk_l=0; #1;
        if(dut.sc_add_h!==8)$fatal(1,"UTR address did not follow bus");
        wbus=14; #1;
        if(dut.sc_add_h!==14)$fatal(1,"UTR address latch closed early");
        b_clk_l=1; #1; wctrl=0; wbus=1; #1; b_clk_l=0; #1;
        if(dut.disable_cmi_reg_h!==1)$fatal(1,"UTR reference-cache latch did not follow bus");
        wbus=0; #1;
        if(dut.disable_cmi_reg_h!==0)$fatal(1,"UTR reference-cache latch closed early");
        $display("PASS: UTR initialize, S/C address and reference-cache latch"); $finish;
    end
endmodule
