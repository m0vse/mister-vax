`timescale 1ns/1ps
module utr_address_phase_tb;
    reg clk=1, are_l=1;
    dc628_utr dut(.b_clk_l(clk),.add_reg_ena_l(are_l),.phase_1_h(1'b0),
        .prefetch_l(1'b1));
    initial begin
        #2;are_l=0;#2;
        if(dut.add_reg_ena_del_h!==0) $fatal(1,"UTR delay changed without falling edge");
        clk=0;#2;
        if(dut.add_reg_ena_del_h!==1) $fatal(1,"UTR did not capture falling B CLK L");
        are_l=1;#2;
        if(dut.add_reg_ena_del_h!==0) $fatal(1,"UTR asynchronous clear missing");
        clk=1;#2;are_l=0;#2;
        if(dut.add_reg_ena_del_h!==0) $fatal(1,"UTR captured wrong edge");
        clk=0;#2;
        if(dut.add_reg_ena_del_h!==1) $fatal(1,"UTR second capture missing");
        $display("PASS UTR delayed address-enable falling edge and asynchronous clear");$finish;
    end
endmodule
