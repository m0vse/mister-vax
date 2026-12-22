`timescale 1ns/1ps
module mic_completion_latch_tb;
    reg clear=1,valid_l=1;
    ka750_mic dut();
    initial begin
        force dut.b_clk_h=clear;
        force dut.status_valid_l=valid_l;
        #2;valid_l=0;#2;
        if(dut.e4b_q_h!==0) $fatal(1,"Completion clear priority");
        clear=0;#2;
        if(dut.e4b_q_h!==1) $fatal(1,"Completion preset lost when clear released");
        valid_l=1;#2;
        if(dut.e4b_q_h!==1) $fatal(1,"Completion latch failed to retain state");
        clear=1;#2;
        if(dut.e4b_q_h!==0) $fatal(1,"Completion clear failed");
        $display("PASS: MIC completion preset survives release of dominant clear");$finish;
    end
endmodule
