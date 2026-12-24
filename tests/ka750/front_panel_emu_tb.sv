`timescale 1ns/1ps
// Host/PLL stubs supply controls only. CPU, panel and video are the real RTL.
`include "support/mister_pll_model.sv"
module hps_io #(parameter CONF_STR="",VDNUM=3)(
    output reg img_readonly=0,output reg [VDNUM-1:0] img_mounted=0,output reg [63:0] img_size=0,
    input [31:0] sd_lba[VDNUM],input [5:0] sd_blk_cnt[VDNUM],input [7:0] sd_buff_din[VDNUM],
    input [VDNUM-1:0] sd_rd,sd_wr,output reg [VDNUM-1:0] sd_ack=0,output reg sd_buff_wr=0,
    output reg [13:0] sd_buff_addr=0,output reg [7:0] sd_buff_dout=0,
    output [10:0] ps2_key,
    input clk_sys, inout [45:0] HPS_BUS,
    output [127:0] status,output [1:0] buttons,
    output ioctl_download,ioctl_wr, output [15:0] ioctl_index,
    output [26:0] ioctl_addr, output [7:0] ioctl_dout,
    input ioctl_wait, input [7:0] ioctl_din,input ioctl_upload_req,
    input [15:0] status_menumask,input status_set,info_req
);
    reg [127:0] controls=0;
    reg [10:0] keyboard=0;
    reg downloading=0,wr=0;
    reg [15:0] index=0;
    reg [26:0] address=0;
    reg [7:0] data=0;
    assign ps2_key=keyboard;
    assign status=controls,buttons=0,ioctl_download=downloading,ioctl_wr=wr;
    assign ioctl_index=index,ioctl_addr=address,ioctl_dout=data;
endmodule
module front_panel_emu_tb;
    reg clk=0,rst=1;
    always #20 clk=~clk;
    wire [45:0] hps;
    emu dut(.CLK_50M(clk),.RESET(rst),.HPS_BUS(hps));
    task settle;begin repeat(4) @(negedge clk);end endtask
    initial begin
        settle;rst=0;repeat(1100) @(negedge clk);
        if(dut.reset !== 0 || dut.machine.dpm.fp_boot_h !== 3 ||
           dut.machine.dpm.fp_start_h !== 3 || dut.machine.dpm.frnt_pnl_lock_h !== 0)
            $fatal(1,"Default panel not connected to actual DPM");
        dut.hps_io.controls[3:2]=3;dut.hps_io.controls[5:4]=2;settle;
        if(dut.machine.dpm.fp_boot_h !== 0 || dut.machine.dpm.fp_start_h !== 0)
            $fatal(1,"OSD boot/action did not reach DPM");
        dut.hps_io.controls[9]=1;settle;
        if(dut.reset !== 1) $fatal(1,"Local panel Reset ignored");
        dut.hps_io.controls[8:6]=1;settle;
        if(dut.reset !== 0 || dut.machine.dpm.frnt_pnl_lock_h !== 1)
            $fatal(1,"Secure key failed to inhibit panel Reset");
        dut.hps_io.controls[0]=1;settle;
        if(dut.reset !== 1) $fatal(1,"Explicit service reset failed");
        dut.hps_io.controls[0]=0;dut.hps_io.controls[9]=0;
        dut.hps_io.controls[8:6]=3;settle;
        if(dut.panel_remote !== 1 || dut.panel_power !== 1 || dut.reset !== 0)
            $fatal(1,"Remote-Secure panel mismatch");
        dut.hps_io.controls[8:6]=4;settle;
        if(dut.panel_power !== 0 || dut.reset !== 1)
            $fatal(1,"Off key failed to hold guest reset");
        $display("PASS: complete emu OSD-to-DPM panel wiring, locked reset, service reset and guest power");
        $finish;
    end
endmodule
