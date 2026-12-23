// Read-only TU58 RSP/MRSP character controller. DEC EK-0TU58-UG-004 ch.3.
// The backing store is synchronous; byte pacing leaves its address settled.
module mister_tu58 #(parameter CHARACTER_CYCLES=13021, TURNAROUND_CYCLES=52084)(
 input clk,reset,send_break,host_valid,input [7:0] host_data,
 output device_valid,output reg [7:0] device_data,input device_ready,
 input present,output [17:0] media_address,input [7:0] media_data,
 output media_request,input media_ready,
 output reg protocol_error=0,output reg [15:0] read_commands=0,output tape_motion);
reg [7:0] cmd[0:11];
reg [3:0] rx_index=0;
reg [15:0] rx_sum=0;
reg [7:0] rx_low=0;
reg init_one=0,paused=0,mrsp=0,credit=1;
localparam IDLE=0,CONTINUE=1,DATA=2,ENDING=3;
reg [1:0] state=IDLE;
reg [17:0] offset=0;
reg [16:0] remaining=0;
reg [15:0] actual=0;
reg [7:0] success=0,unit_number=0;
reg [7:0] length=0;
reg [8:0] index=0;
reg [15:0] tx_sum=0;
reg [7:0] tx_low=0;
reg [31:0] delay_count=0;
function [15:0] add_word(input [15:0] a,b);
 reg [16:0] s;
 begin s={1'b0,a}+{1'b0,b};add_word=s[15:0]+s[16];end
endfunction
wire [18:0] requested_offset=cmd[3][7]?{cmd[11][2:0],cmd[10],7'b0}:{cmd[11][0],cmd[10],9'b0};
wire bad_block=cmd[3][7]?(cmd[11]>=8):(cmd[11]>=2);
wire [16:0] requested_count={1'b0,cmd[9],cmd[8]};
wire [18:0] available=19'd262144-requested_offset;
wire [16:0] transfer_count=available<requested_count?available[16:0]:requested_count;
wire [8:0] packet_end=state==DATA?{1'b0,length}+9'd3:9'd13;
assign media_address=offset+index-2;
// The tape-motion lamp covers the complete read transfer, including byte pacing.
assign tape_motion=present && state==DATA && !reset && !send_break;
assign media_request=state==DATA && index>=2 && index<packet_end-1 && !reset && !send_break;
assign device_valid=(!media_request || media_ready) && state!=IDLE && delay_count==0 && !paused && (!mrsp || credit) && !send_break && !reset;
always @* begin
 device_data=0;
 if(state==CONTINUE)device_data=16;
 else if(index==0)device_data=state==DATA?1:2;
 else if(index==1)device_data=state==DATA?length:10;
 else if(index==packet_end-1)device_data=tx_sum[7:0];
 else if(index==packet_end)device_data=tx_sum[15:8];
 else if(state==DATA)device_data=media_data;
 else case(index)
  2:device_data=64;3:device_data=success;4:device_data=unit_number;
  8:device_data=actual[7:0];9:device_data=actual[15:8];
  default:device_data=0;
 endcase
end
always @(posedge clk)begin
 if(reset || send_break)begin
  rx_index<=0;rx_sum<=0;init_one<=0;paused<=0;mrsp<=0;credit<=1;
  state<=IDLE;delay_count<=0;index<=0;tx_sum<=0;tx_low<=0;
  if(reset)begin protocol_error<=0;read_commands<=0;end
 end else begin
  if(delay_count!=0)delay_count<=delay_count-1'b1;
  if(host_valid)begin
   if(rx_index!=0)begin
    if(rx_index<12)cmd[rx_index]<=host_data;
    if(!rx_index[0])rx_low<=host_data;
    else if(rx_index<12)rx_sum<=add_word(rx_sum,{host_data,rx_low});
    if(rx_index==13)begin
     rx_index<=0;
     if({host_data,rx_low}!=rx_sum || (mrsp && !credit))begin
      protocol_error<=1;state<=IDLE;
     end else begin
      mrsp<=cmd[5][3];credit<=1;index<=0;tx_sum<=0;tx_low<=0;
      delay_count<=TURNAROUND_CYCLES;unit_number<=cmd[4];actual<=0;
      state<=ENDING;success<=0;
      if(cmd[2]==0 || cmd[2]==1)begin end
      else if(cmd[4]>1)success<=8'hf8;
      else if(cmd[4]==1 || !present)success<=8'hf7;
      else if(bad_block)success<=8'hc9;
      else if(cmd[2]==3)success<=8'hf5;
      else if(cmd[2]==2)begin
       read_commands<=read_commands+1'b1;offset<=requested_offset[17:0];
       remaining<=transfer_count;actual<=transfer_count[15:0];
       success<=transfer_count==requested_count?0:8'hfe;
       if(transfer_count!=0)begin
        state<=DATA;length<=transfer_count>128?128:transfer_count[7:0];
       end
      end else if(cmd[2]!=5 && cmd[2]!=7 && cmd[2]!=8)success<=8'hd0;
     end
    end else rx_index<=rx_index+1'b1;
    if(rx_index==1 && host_data!=10)begin rx_index<=0;protocol_error<=1;state<=IDLE;end
   end else case(host_data)
    2:begin cmd[0]<=2;rx_index<=1;rx_sum<=0;rx_low<=2;end
    4:begin
     init_one<=1;
     if(init_one)begin state<=CONTINUE;delay_count<=TURNAROUND_CYCLES;mrsp<=0;credit<=1;end
    end
    16,17:begin paused<=0;credit<=1;end
    19:paused<=1;
    default:begin protocol_error<=1;state<=IDLE;end
   endcase
  end
  if(device_valid && device_ready)begin
   delay_count<=CHARACTER_CYCLES;credit<=0;
   if(state==CONTINUE)begin state<=IDLE;init_one<=0;end
   else begin
    if(index<packet_end-1)begin
     if(!index[0])begin
      tx_low<=device_data;
      if(state==DATA && index=={1'b0,length}+1 && length[0])tx_sum<=add_word(tx_sum,{8'b0,device_data});
     end else tx_sum<=add_word(tx_sum,{device_data,tx_low});
    end
    if(index==packet_end)begin
     index<=0;tx_sum<=0;
     if(state==DATA)begin
      offset<=offset+length;remaining<=remaining-length;
      if(remaining==length)state<=ENDING;
      else length<=remaining-length>128?128:remaining-length;
     end else state<=IDLE;
    end else index<=index+1'b1;
   end
  end
 end
end
endmodule
