`timescale 1ns/1ps
module cmk_status_reference_tb;
    reg clk=1,d=0;
    wire valid_l;
    reg seen=0;
    integer glitches=0;
    dc623_cmk dut(.b_clk_l(clk),.mseq_init_l(1'b1),.m_clk_en_h(1'b0),
        .d_clk_en_h(1'b0),.bus_4_h(1'b0),.lbus_h(4'h7),.status_valid_l(valid_l));
    // Real CAK/ADK/UTR receiver topology: a positive-edge FF whose clear
    // is the active-low status output when status is inactive.
    always @(posedge clk or posedge valid_l)
        if(valid_l)seen<=0;else seen<=1;
    always @(posedge valid_l) if(d)glitches=glitches+1;
    initial begin
        force dut._sv_d_h=d;
        #2; clk=0; #2; d=1; #2;
        if(valid_l!==0) $fatal(1,"Missing low-phase lookahead status");
        clk=1; #2;
        if(valid_l!==0 || seen!==1 || glitches!=0)
            $fatal(1,"Status handoff cleared real receiver: seen=%b glitches=%d",seen,glitches);
        d=0; #2; if(valid_l!==0) $fatal(1,"Status FF did not hold high half-cycle");
        clk=0; #2; if(valid_l!==0) $fatal(1,"Status FF did not hold until next rising edge");
        clk=1; #2; if(valid_l!==1 || seen!==0) $fatal(1,"Status did not release");
        $display("PASS CMK lookahead-to-FF handoff and asynchronous receiver"); $finish;
    end
endmodule
