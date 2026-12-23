`timescale 1ns/1ps
`include "mister_rdm_tb.sv"
module mister_rdm_mode_tb;
reg clk=0,rst=1;always #20 clk=~clk;
wire [45:0] hps;
emu dut(.CLK_50M(clk),.RESET(rst),.HPS_BUS(hps));
task settle;begin repeat(8)@(negedge clk);end endtask
initial begin
 settle;rst=0;repeat(1100)@(negedge clk);
 if(!dut.rdm_active)$fatal(1,"Default RDM selection");
 dut.hps_io.controls[10]=1;settle;dut.hps_io.controls[10]=0;
 if(dut.rdm_active)$fatal(1,"CPU tests did not acquire maintenance bus");
 dut.hps_io.downloading=1;settle;
 if(!dut.rdm_active || !dut.rdm_reset)$fatal(1,"Cartridge load did not select/reset RDM");
 dut.hps_io.downloading=0;settle;
 if(!dut.rdm_active || dut.cartridge_present)$fatal(1,"Empty download left old cartridge mounted");
 dut.hps_io.controls[11]=1;settle;dut.hps_io.controls[11]=0;
 if(dut.rdm_active)$fatal(1,"VAX console did not acquire bus");
 dut.hps_io.controls[16]=1;settle;dut.hps_io.controls[16]=0;settle;
 if(!dut.rdm_active || dut.cartridge_present)$fatal(1,"Eject did not select empty RDM");
 $display("PASS RDM default, CPU/console bus ownership and cartridge load/eject handoff");$finish;
end
endmodule
