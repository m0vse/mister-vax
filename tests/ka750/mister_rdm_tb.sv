`timescale 1ns/1ps
// HPS/PLL stimulus only. CPU, memories, tape controller, terminal and VAX
// sampled-state boards are exactly the prepared synthesis sources.
module pll(input refclk,rst,output outclk_0,locked);
assign outclk_0=refclk,locked=~rst;
endmodule
module hps_io #(parameter CONF_STR="")(
 output [10:0] ps2_key,input clk_sys,inout [45:0] HPS_BUS,
 output [127:0] status,output [1:0] buttons,
 output ioctl_download,ioctl_wr,output [15:0] ioctl_index,
 output [26:0] ioctl_addr,output [7:0] ioctl_dout,
 input ioctl_wait,input [7:0] ioctl_din,input ioctl_upload_req,
 input [15:0] status_menumask,input status_set,info_req);
reg [127:0] controls=0;reg [10:0] keyboard=0;
reg downloading=0,wr=0;reg [15:0] index=2;
reg [26:0] address=0;reg [7:0] data=0;
assign status=controls,buttons=0,ps2_key=keyboard;
assign ioctl_download=downloading,ioctl_wr=wr,ioctl_index=index,ioctl_addr=address,ioctl_dout=data;
endmodule
`include "mister_ddram_model.sv"
module mister_rdm_tb;
reg clk=0,rst=1;always #20 clk=~clk;
wire [45:0] hps;
wire ddr_clk,ddr_busy,ddr_rd,ddr_we,ddr_valid;
wire [28:0] ddr_address;wire [7:0] ddr_burst,ddr_be;wire [63:0] ddr_din,ddr_dout;
emu #(.RDM_TAPE_CHARACTER_CYCLES(2048),.RDM_TAPE_TURNAROUND_CYCLES(32768)) dut(
 .CLK_50M(clk),.RESET(rst),.HPS_BUS(hps),
 .DDRAM_CLK(ddr_clk),.DDRAM_BUSY(ddr_busy),.DDRAM_RD(ddr_rd),.DDRAM_WE(ddr_we),
 .DDRAM_ADDR(ddr_address),.DDRAM_BURSTCNT(ddr_burst),.DDRAM_BE(ddr_be),
 .DDRAM_DIN(ddr_din),.DDRAM_DOUT(ddr_dout),.DDRAM_DOUT_READY(ddr_valid));
mister_ddram_model ddr(.clk(ddr_clk),.reset(rst),.address(ddr_address),.burst_count(ddr_burst),
 .be(ddr_be),.rd(ddr_rd),.we(ddr_we),.din(ddr_din),.busy(ddr_busy),.dout(ddr_dout),.dout_ready(ddr_valid));
string transcript="";
reg previous_tx=0,entered=0;
reg [39:0] terminal_tail=0;
reg rdm_prompt_seen=0,mic_prompt_seen=0;
integer cycles=0,f,i,x,y;
always @(negedge clk)begin
 cycles=cycles+1;
 if(dut.rdm.bus_wr && dut.rdm.bus_addr==16'hf80a)begin $display("LOCAL TX WRITE %h PC=%h",dut.rdm.bus_data_out,dut.rdm_pc);$fflush();end
 if(dut.rdm.local_receive)begin $display("LOCAL RX %h PC=%h",dut.console_rx_data,dut.rdm_pc);$fflush();end
 if(cycles%1000000==0)begin $display("PROGRESS cycles=%0d PC=%h reads=%0d",cycles,dut.rdm_pc,dut.rdm_tape_reads);$fflush();end
 if(!dut.rdm_reset && dut.rdm_tx_toggle!=previous_tx)begin
  transcript={transcript,$sformatf("%c",dut.rdm_tx_data)};
  terminal_tail={terminal_tail[31:0],dut.rdm_tx_data};
  if(terminal_tail==40'h52444d3e20)rdm_prompt_seen=1; // RDM> followed by a space
  if(terminal_tail[31:0]==32'h4d49433e)mic_prompt_seen=1; // MIC>
  $display("TERM %02h",dut.rdm_tx_data);
 end
 previous_tx=dut.rdm_tx_toggle;
 if(!dut.rdm_reset && dut.rdm_pc==16'h8400 && !entered)begin
  entered=1;f=$fopen("rdm-loaded.mem","w");
  for(i=16'h8400;i<16'hb200;i=i+1)begin
   if(i%2)$fdisplay(f,"%02h",dut.rdm.ram_odd[(i-32768)/2]);
   else $fdisplay(f,"%02h",dut.rdm.ram_even[(i-32768)/2]);
  end
  $fclose(f);$display("Original ECKAA entry on MiSTer RTL");
 end
 if(cycles>130000000)$fatal(1,"RDM timeout PC=%h reads=%0d output=%s",dut.rdm_pc,dut.rdm_tape_reads,transcript);
end
task keycode(input [7:0] scan,input pressed);
 begin dut.hps_io.keyboard={~dut.hps_io.keyboard[10],pressed,1'b0,scan};repeat(32)@(negedge clk);end
endtask
task control_d;
 begin keycode(8'h14,1);keycode(8'h23,1);keycode(8'h23,0);keycode(8'h14,0);end
endtask
task screenshot(input string name);
 integer file_handle,xx,yy;
 begin
  file_handle=$fopen(name,"w");$fwrite(file_handle,"P3\n640 480\n255\n");
  @(negedge dut.VGA_VS);@(posedge dut.VGA_DE);@(negedge clk);
  for(yy=0;yy<480*640;yy=yy+1)begin
   while(!dut.VGA_DE)@(negedge clk);
   $fwrite(file_handle,"%0d %0d %0d\n",dut.VGA_R,dut.VGA_G,dut.VGA_B);
   @(negedge clk);
  end
  $fclose(file_handle);
 end
endtask
reg [7:0] replacement[0:262143];reg [4095:0] replacement_path;
initial begin
 repeat(10)@(negedge clk);rst=0;repeat(1100)@(negedge clk);
 if(!dut.rdm_active)$fatal(1,"RDM did not start automatically");
 if(!dut.cartridge_present || dut.cartridge_label!=1)$fatal(1,"Built-in cartridge absent");
 dut.hps_io.controls[15]=1;repeat(8)@(negedge clk);dut.hps_io.controls[15]=0;
 wait(dut.rdm.rx_enabled[1]);repeat(20000)@(negedge clk);control_d;
 wait(rdm_prompt_seen);@(negedge clk);
 $display("REACHED RDM> PC=%h",dut.rdm_pc);$fflush();
 keycode(8'h2c,1);keycode(8'h2c,0); // T
 keycode(8'h24,1);keycode(8'h24,0); // E
 keycode(8'h4a,1);keycode(8'h4a,0); // /
 keycode(8'h21,1);keycode(8'h21,0); // C
 keycode(8'h5a,1);keycode(8'h5a,0);
 wait(mic_prompt_seen);@(negedge clk);
 $display("REACHED MIC> PC=%h",dut.rdm_pc);$fflush();
 if(!entered || dut.rdm_tape_reads!=2 || dut.rdm_tape_error || dut.rdm_fault)$fatal(1,"Invalid firmware boot result");
 screenshot("rdm-screen.ppm");
 // Use the real byte downloader to replace the cartridge and identify its label.
 if(!$value$plusargs("REPLACEMENT=%s",replacement_path))$fatal(1,"Missing replacement tape");
 $readmemh(replacement_path,replacement);
 dut.hps_io.downloading=1;@(negedge clk);
 for(i=0;i<262144;i=i+1)begin
  dut.hps_io.address=i;dut.hps_io.data=replacement[i];dut.hps_io.wr=1;
  @(negedge clk);dut.hps_io.wr=0;@(negedge clk);
 end
 dut.hps_io.downloading=0;repeat(8)@(negedge clk);
 if(!dut.cartridge_present || dut.cartridge_label!=2 || dut.cartridge_bad)$fatal(1,"Replacement cartridge/label failed");
 for(i=0;i<262144;i=i+1)if(dut.rdm.cartridge[i]!==replacement[i])$fatal(1,"Downloaded cartridge byte %0d differs",i);
 dut.hps_io.controls[16]=1;repeat(8)@(negedge clk);dut.hps_io.controls[16]=0;
 if(dut.cartridge_present)$fatal(1,"Cartridge eject failed");
 // Truncated downloads cannot leave the previous cartridge mounted.
 dut.hps_io.downloading=1;@(negedge clk);
 dut.hps_io.address=0;dut.hps_io.data=0;dut.hps_io.wr=1;@(negedge clk);
 dut.hps_io.wr=0;dut.hps_io.downloading=0;repeat(8)@(negedge clk);
 if(dut.cartridge_present)$fatal(1,"Truncated cartridge mounted");
 $display("PASS original RDM cold boot, TE/C, ECKAA, MIC>, real terminal, cartridge replacement, label, eject, truncation");$finish;
end
endmodule
