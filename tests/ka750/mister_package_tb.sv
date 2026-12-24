`timescale 1ns/1ps
// Replay the packaged binary files through the real emu byte downloader.
// Only the external HPS transport and PLL are replaced with stimulus sources.
`include "support/mister_pll_model.sv"
module hps_io #(parameter CONF_STR="",VDNUM=3)(
    output reg img_readonly=0,output reg [VDNUM-1:0] img_mounted=0,output reg [63:0] img_size=0,
    input [31:0] sd_lba[VDNUM],input [5:0] sd_blk_cnt[VDNUM],input [7:0] sd_buff_din[VDNUM],
    input [VDNUM-1:0] sd_rd,sd_wr,output reg [VDNUM-1:0] sd_ack=0,output reg sd_buff_wr=0,
    output reg [13:0] sd_buff_addr=0,output reg [7:0] sd_buff_dout=0,
    output [10:0] ps2_key,
    input clk_sys,inout [45:0] HPS_BUS,output [127:0] status,
    output [1:0] buttons,output ioctl_download,ioctl_wr,
    output [15:0] ioctl_index,output [26:0] ioctl_addr,output [7:0] ioctl_dout,
    input ioctl_wait,input [7:0] ioctl_din,input ioctl_upload_req,
    input [15:0] status_menumask,input status_set,info_req
);
    reg [127:0] controls=0;
    reg [10:0] keyboard=0;
    assign ps2_key=keyboard;
    reg downloading=0,wr=0;
    reg [26:0] address=0;
    reg [7:0] data=0;
    assign status=controls,buttons=0,ioctl_index=1;
    assign ioctl_download=downloading,ioctl_wr=wr,ioctl_addr=address,ioctl_dout=data;
endmodule
module mister_package_tb;
    reg clk=0,rst=1;
    always #20 clk=~clk;
    wire [45:0] hps;
    emu dut(.CLK_50M(clk),.RESET(rst),.HPS_BUS(hps));
    string folder,file;
    reg [31:0] patterns[0:5];
    reg [7:0] wanted;
    integer n,i,checks=0;
    task settle;begin repeat(8) @(negedge clk);end endtask
    task service_reset;
        begin
            dut.hps_io.controls[0]=1;settle;
            if(dut.reset!==1 || dut.machine.execution.holding!==0)
                $fatal(1,"Service reset did not clear real CPU WH");
            dut.hps_io.controls[0]=0;settle;
        end
    endtask
    task load(input string path);
        integer fd,value,count;
        begin
            fd=$fopen(path,"rb");
            if(!fd) $fatal(1,"Cannot open package file %s",path);
            dut.hps_io.downloading=1;dut.hps_io.address=0;count=0;
            value=$fgetc(fd);
            while(value>=0) begin
                while(dut.hps_io.ioctl_wait) @(negedge clk);
                dut.hps_io.data=value;dut.hps_io.wr=1;
                @(negedge clk);dut.hps_io.wr=0;
                dut.hps_io.address=dut.hps_io.address+1;count=count+1;
                @(negedge clk);value=$fgetc(fd);
            end
            $fclose(fd);
            while(dut.hps_io.ioctl_wait) @(negedge clk);
            dut.hps_io.downloading=0;settle;
            if(count==0 || count%3) $fatal(1,"Bad RDM record boundary %s",path);
            if(dut.file_loaded!==1 || dut.file_bytes!==count)
                $fatal(1,"File feedback wrong for %s: got %d bytes expected %d",path,dut.file_bytes,count);
        end
    endtask
    task readback(input string name,input [7:0] value,input [7:0] mask);
        begin
            load({folder,"/games/VAX750/Diagnostics/Inspect/",name,".RDM"});
            if((dut.display_status[7:0]&mask)!==value)
                $fatal(1,"Packaged selector %s got %h mask %h expected %h",name,dut.display_status[7:0],mask,value);
            checks=checks+1;
        end
    endtask
    initial begin
        if(!$value$plusargs("package=%s",folder)) $fatal(1,"Missing package path");
        patterns[0]=32'haaaaaaaa;patterns[1]=32'h55555555;patterns[2]=32'h33333333;
        patterns[3]=32'h0f0f0f0f;patterns[4]=32'h00ff00ff;patterns[5]=32'h0000ffff;
        settle;rst=0;repeat(1100) @(negedge clk);
        if(dut.panel_power!==1 || dut.panel_boot!==3 || dut.panel_start!==3)
            $fatal(1,"Unexpected power-up panel defaults");
        dut.hps_io.controls[1]=1; // Actual Bus monitor selection.
        for(n=0;n<6;n=n+1) begin
            dut.hps_io.controls[8:6]=0;service_reset;
            file=$sformatf("%s/games/VAX750/Diagnostics/CPU/literal-%08x.RDM",folder,patterns[n]);
            load(file);
            if(dut.machine.execution.holding!==patterns[n] || dut.stopped!==1 || dut.parity_error!==0)
                $fatal(1,"Downloaded CPU program %0d WH=%h stopped=%b parity=%b",n,dut.machine.execution.holding,dut.stopped,dut.parity_error);
            if(dut.display_status[7:0]!==patterns[n][7:0] || dut.display_status[10]!==1)
                $fatal(1,"Initial hardware-visible readback/status wrong");
            for(i=0;i<4;i=i+1) begin
                wanted=(patterns[n]>>(8*i))&255;
                readback($sformatf("wh-byte-%0d",i),wanted,8'hff);
                if(dut.machine.execution.holding!==patterns[n])
                    $fatal(1,"Inspection file changed CPU capture");
            end
            readback("clock-status",8'h80,8'h80);
            // F827[7:6] return the effective stopped-clock controls; the
            // execution pointer occupies [5:0]. Check both fields.
            readback("execute-pointer",8'hc4,8'hff);
            readback("trace-low",8'h03,8'hff);
            readback("trace-high",8'h18,8'hff);
            readback("wh-byte-0",patterns[n][7:0],8'hff);
            if(n==0) begin
                dut.hps_io.controls[9]=1;settle;
                if(dut.reset!==1 || dut.machine.execution.holding!==0 || dut.rdm_active!==0)
                    $fatal(1,"Local panel Reset did not clear captured CPU result");
                dut.hps_io.controls[9]=0;settle;
            end
            if(n==1) begin
                dut.hps_io.controls[8:6]=1;dut.hps_io.controls[9]=1;settle;
                if(dut.reset!==0 || dut.machine.execution.holding!==patterns[n])
                    $fatal(1,"Secure panel Reset changed CPU capture");
                dut.hps_io.controls[9]=0;service_reset;
                if(dut.machine.execution.holding!==0 || dut.rdm_active!==0)
                    $fatal(1,"Secure service Reset failed");
            end
            $display("PASS: actual emu downloader, literal-%08x, four WH bytes, STOP/pointer/trace",patterns[n]);
        end
        dut.hps_io.controls[3:2]=3;dut.hps_io.controls[5:4]=2;settle;
        if(dut.machine.dpm.fp_boot_h!==0 || dut.machine.dpm.fp_start_h!==0)
            $fatal(1,"Panel selectors did not reach actual DPM");
        dut.hps_io.controls[8:6]=3;settle;
        if(dut.panel_remote!==1 || dut.reset!==0) $fatal(1,"Remote-Secure state wrong");
        dut.hps_io.controls[8:6]=4;settle;
        if(dut.panel_power!==0 || dut.reset!==1 || dut.machine.execution.holding!==0)
            $fatal(1,"Off did not hold CPU reset");
        if(checks!=54) $fatal(1,"Missing packaged readback checks");
        $display("PASS: package replay, 54 visible register comparisons, panel lock/reset/power controls");
        $finish;
    end
    initial begin #150000000; $fatal(1,"Package replay timeout");end
endmodule
