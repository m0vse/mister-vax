`timescale 1ns/1ps
// Read-only cartridge peripheral for RTL simulation. DEC EK-0TU58-UG-004 ch.3.
// Character endpoint: paced asynchronous RSP; not a magnetic transport model.
module tu58_drive #(parameter CHARACTER_CYCLES=2048, TURNAROUND_CYCLES=32768)(
 input clk, reset, send_break, host_valid, input [7:0] host_data,
 input receive_enabled, output reg device_valid=0, output reg [7:0] device_data=0);
reg [7:0] cartridge[0:262143], packet[0:13], queue[0:70000];
reg [4095:0] image_path;
integer head=0,tail=0,index=0,inits=0,delay_count=0,reads=0;
integer j,k,n,offset,count,unit_number,total;
reg paused=0, mrsp=0, credit=1;
initial begin
 if(!$value$plusargs("TAPE=%s",image_path))$fatal(1,"Missing TU58 cartridge");
 $readmemh(image_path,cartridge);
end
task append_checksum;
 input integer start;
 integer p,s;
 begin
  s=0;
  for(p=start;p<tail;p=p+2)begin
   s=s+queue[p];if(p+1<tail)s=s+(queue[p+1]<<8);
   s=(s&65535)+(s>>16);
  end
  queue[tail]=s&255;queue[tail+1]=(s>>8)&255;tail=tail+2;
 end
endtask
task end_packet;
 input integer code,actual;
 integer start,p;
 begin
  start=tail;
  for(p=0;p<14;p=p+1)queue[tail+p]=0;
  queue[tail]=2;queue[tail+1]=10;queue[tail+2]=64;queue[tail+3]=code;
  queue[tail+4]=packet[4];queue[tail+8]=actual&255;queue[tail+9]=actual>>8;
  tail=tail+12;append_checksum(start);
 end
endtask
task execute_command;
 integer s,p,expected;
 begin
  s=0;for(p=0;p<12;p=p+2)begin s=s+packet[p]+(packet[p+1]<<8);s=(s&65535)+(s>>16);end
  expected=packet[12]+(packet[13]<<8);
  if(s!=expected)$fatal(1,"Bad host TU58 checksum %h != %h",s,expected);
  if(head!=tail)$fatal(1,"TU58 command while response pending");
  head=0;tail=0;delay_count=TURNAROUND_CYCLES;
  if(mrsp && !credit)$fatal(1,"MRSP command without final CONTINUE");
  if(!mrsp)credit=1;
  mrsp=packet[5][3];
  unit_number=packet[4];count=packet[8]+(packet[9]<<8);
  offset=(packet[10]+(packet[11]<<8))*(packet[3][7]?128:512);
  $display("TU58 COMMAND op=%0d unit=%0d offset=%0d count=%0d switches=%h",packet[2],unit_number,offset,count,packet[5]);
  if(packet[2]==0 || packet[2]==1)end_packet(0,0); // NOP/INIT ignore unit and position.
  else if(unit_number>1)end_packet(-8,0);
  else if(unit_number==1)end_packet(-9,0);
  else if(offset>=262144)end_packet(-55,0);
  else case(packet[2])
   7,8: end_packet(0,0);
   5: end_packet(0,0);
   3: end_packet(-11,0); // Write-protected mounted cartridge.
   2: begin
    reads=reads+1;total=count;
    if(offset+total>262144)total=262144-offset;
    for(j=0;j<total;j=j+128)begin
     n=total-j;if(n>128)n=128;
     k=tail;queue[tail]=1;queue[tail+1]=n;tail=tail+2;
     for(p=0;p<n;p=p+1)begin queue[tail]=cartridge[offset+j+p];tail=tail+1;end
     append_checksum(k);
    end
    end_packet(total==count?0:-2,total);
   end
   default:end_packet(-48,0);
  endcase
 end
endtask
always @(posedge clk)begin
 device_valid<=0;
 if(reset || send_break)begin
  head=0;tail=0;index=0;inits=0;paused=0;mrsp=0;credit=1;delay_count=0;
 end else begin
  if(host_valid)begin
   if(index!=0)begin
    packet[index]=host_data;index=index+1;
    if(index==2 && host_data!=10)$fatal(1,"Invalid TU58 command length");
    if(index==14)begin index=0;execute_command;end
   end else case(host_data)
    4:begin inits=inits+1;if(inits==2)begin head=0;tail=1;queue[0]=16;delay_count=TURNAROUND_CYCLES;end end
    2:begin packet[0]=2;index=1;end
    16,17:begin paused=0;credit=1;end
    19:paused=1;
    default:$fatal(1,"Unexpected TU58 host byte %h",host_data);
   endcase
  end
  if(delay_count>0)delay_count=delay_count-1;
  if(head<tail && receive_enabled && !paused && (!mrsp || credit) && delay_count==0)begin
   device_valid<=1;device_data<=queue[head];head=head+1;
   delay_count=CHARACTER_CYCLES;credit=0;
  end
 end
end
endmodule
