// VESA 1024x768: 65 MHz, 1344x806 total, approximately 60.004 Hz.
module mister_video_timing(
 input clk,reset,
 output reg [10:0] x=0,
 output reg [9:0] y=0,
 output visible,hs,vs
);
always @(posedge clk)begin
 if(reset)begin x<=0;y<=0;end
 else if(x==1343)begin x<=0;if(y==805)y<=0;else y<=y+1'b1;end
 else x<=x+1'b1;
end
assign visible=x<1024 && y<768;
assign hs=!(x>=1048 && x<1184);
assign vs=!(y>=771 && y<777);
endmodule
