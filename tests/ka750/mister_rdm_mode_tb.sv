`timescale 1ns/1ps
`include "mister_rdm_tb.sv"
module mister_rdm_mode_tb;
reg clk=0,rst=1;always #20 clk=~clk;
wire [45:0] hps;
emu dut(.CLK_50M(clk),.RESET(rst),.HPS_BUS(hps));
task settle;begin repeat(8)@(negedge clk);end endtask
initial begin
 settle;rst=0;repeat(1100)@(negedge clk);
 if(dut.rdm_active || !(dut.console_start_pending || dut.console_active))
    $fatal(1,"Automatic console startup missing");
 dut.hps_io.controls[10]=1;settle;dut.hps_io.controls[10]=0;
 if(dut.rdm_active || dut.console_start_pending)$fatal(1,"CPU tests did not acquire maintenance bus");
 dut.hps_io.img_size=262144;dut.hps_io.img_mounted=1;settle;
 dut.hps_io.img_mounted=0;settle;
 if(!dut.sd_rd || dut.sd_lba[0]!==0 || dut.rdm_active)$fatal(1,"Mount did not request block zero");
 dut.hps_io.img_size=0;dut.hps_io.img_mounted=1;settle;
 dut.hps_io.img_mounted=0;settle;
 if(dut.sd_rd || dut.cartridge_present || dut.mount_busy)$fatal(1,"Eject during transfer failed");
 dut.hps_io.img_size=100;dut.hps_io.img_mounted=1;settle;
 dut.hps_io.img_mounted=0;settle;
 if(!dut.mount_bad || dut.sd_rd || dut.cartridge_present)$fatal(1,"Wrong size accepted");
 $display("PASS automatic console, service ownership, S0 mount and eject");$finish;
end
endmodule
