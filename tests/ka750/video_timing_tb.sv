`timescale 1ns/1ps
module video_timing_tb;
reg clk=0,reset=1;
always #5 clk=~clk;
wire [10:0] x;wire [9:0] y;
wire visible,hs,vs;
mister_video_timing dut(clk,reset,x,y,visible,hs,vs);
integer i,active=0,hactive=0,vactive=0,first_h=-1,first_v=-1;
initial begin
 repeat(2)@(negedge clk);reset=0;
 for(i=0;i<1344*806;i=i+1)begin
  #1;
  if(x!==i%1344 || y!==i/1344)$fatal(1,"Raster count at %0d",i);
  if(visible)active=active+1;
  if(!hs)begin hactive=hactive+1;if(first_h<0)first_h=i;end
  if(!vs)begin vactive=vactive+1;if(first_v<0)first_v=i;end
  @(negedge clk);
 end
 if(x!==0 || y!==0 || active!=1024*768 || hactive!=136*806 || vactive!=6*1344 ||
    first_h!=1048 || first_v!=771*1344)$fatal(1,"XGA active/sync/frame dimensions");
 $display("PASS XGA 1024x768 active, 1344x806 total, HS/VS position, width and frame wrap");$finish;
end
endmodule
