`timescale 1ns/1ps
// DC626 p.32 explicitly defines SET=ADD REG ENA H and
// RESET=STATUS VAL H + PROC INIT H. No clock is needed for this RS state.
module adk_cycle_reset_tb;
    reg phase=1;
    reg [3:0] bus=5;
    dc626_adk dut(.b_clk_l(1'b0),.status_valid_l(1'b1),.lbus_h(bus),
        .bus_4_h(1'b0),.m_clk_en_h(1'b0),.d_clk_en_h(1'b0),.phase_1_h(phase));
    initial begin
        #2;force dut.add_reg_ena_h=1;#2;
        if(dut.cyc_in_prog_h!==1) $fatal(1,"ADK cycle state did not set");
        force dut.add_reg_ena_h=0;#2;
        if(dut.cyc_in_prog_h!==1) $fatal(1,"ADK cycle state did not hold");
        phase=0;bus=1;#2;
        if(dut.proc_init_h!==1 || dut.cyc_in_prog_h!==0)
            $fatal(1,"ADK processor initialization did not clear cycle state");
        phase=1;bus=5;#2;
        if(dut.cyc_in_prog_h!==0) $fatal(1,"ADK reset did not persist");
        $display("PASS ADK documented asynchronous cycle-state initialization");$finish;
    end
endmodule
