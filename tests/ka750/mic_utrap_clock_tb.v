`timescale 1ns/1ps
// MIC18 E22 pin10: DPM M CLK ENABLE H; pin5 is a different, inverted net.
module mic_utrap_clock_tb;
    reg clock=0,enable=0,trap_l=1;
    ka750_mic dut(.b_clk_l(clock),.dpm_m_clk_en_h(enable));
    task tick;begin #2;clock=1;#2;clock=0;#2;end endtask
    initial begin
        force dut.sac_reset_h=0;
        force dut.utrap_l=trap_l;
        tick;
        if(dut.latched_utrap_h!==0) $fatal(1,"Unexpected microtrap");
        trap_l=0;tick;
        if(dut.latched_utrap_h!==1) $fatal(1,"Microtrap not latched while M clock stalled");
        enable=1;tick;
        if(dut.latched_utrap_h!==0) $fatal(1,"M clock enable did not release trap latch");
        enable=0;trap_l=1;tick;
        if(dut.latched_utrap_h!==0) $fatal(1,"Microtrap latch did not clear");
        $display("PASS: MIC18 E22 M-clock polarity and microtrap capture during stall");$finish;
    end
endmodule
