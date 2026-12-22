`timescale 1ns/1ps
// DC609 p.20: capture MA at falling BCLK and hold it when LATCH MA is
// sampled low at the next rise; reopen on a subsequent rise with it high.
module add_ma_phase_tb;
    reg clk=0, latch_ma=1;
    reg [1:0] select=3;
    reg [7:0] wb=8'h12;
    wire [7:0] ma;
    dc609_add dut(.b_clk_l(clk),.latch_ma_l(latch_ma),.wbus_h(wb),.ma_h(ma),
        .ma_select_h(select),.asrc_sel_h(3'b100),.bsrc_sel_h(2'b00),
        .ena_va_l(1'b0),.ena_va_save_l(1'b1),.ena_pc_l(1'b1),
        .ena_pc_backup_l(1'b1),.force_ma_h(1'b0),.comp_h(1'b0),.id_h(1'b0),.ici_l(1'b1),.aci_l(1'b1));
    initial begin
        #2;clk=1;#2;
        if(ma!==8'h12) $fatal(1,"MA did not open during high phase");
        clk=0;wb=8'h34;#2;
        if(ma!==8'h12) $fatal(1,"MA changed during low phase");
        clk=1;#2;
        if(ma!==8'h34) $fatal(1,"MA did not follow high-phase VA change");
        clk=0;latch_ma=0;wb=8'h56;#2;clk=1;#2;
        if(ma!==8'h34) $fatal(1,"MA did not retain previous falling-edge data");
        clk=0;wb=8'h78;#2;clk=1;#2;
        if(ma!==8'h34) $fatal(1,"Closed MA followed new address");
        clk=0;latch_ma=1;#2;clk=1;#2;
        if(ma!==8'h78) $fatal(1,"MA did not reopen");
        $display("PASS ADD MA high-phase transparency and previous-falling-edge hold");$finish;
    end
endmodule
