`timescale 1ns/1ps
module tu58_drive_tb;
reg clk=0,reset=1,send_break=0,host_valid=0,receive_enabled=1;
reg [7:0] host_data=0;
wire device_valid;wire [7:0] device_data;
always #5 clk=~clk;
tu58_drive #(.CHARACTER_CYCLES(4),.TURNAROUND_CYCLES(8)) dut(.*);
reg [7:0] received[0:2047],cmd[0:13];
integer got=0,i,p,sum,start;
always @(posedge clk)if(device_valid)begin received[got]=device_data;got=got+1;end
task send;
 input [7:0] value;
 begin @(negedge clk);host_data=value;host_valid=1;@(negedge clk);host_valid=0;end
endtask
task wait_bytes;
 input integer target;
 integer timeout_count;
 begin
  timeout_count=0;
  while(got<target && timeout_count<10000)begin @(negedge clk);timeout_count=timeout_count+1;end
  if(got!=target)$fatal(1,"TU58 byte count got=%0d expected=%0d",got,target);
 end
endtask
task command_packet;
 input integer op,unit_number,block_number,count,modifier,switches;
 integer j,s;
 begin
  got=0;for(j=0;j<14;j=j+1)cmd[j]=0;
  cmd[0]=2;cmd[1]=10;cmd[2]=op;cmd[3]=modifier;cmd[4]=unit_number;cmd[5]=switches;
  cmd[8]=count;cmd[9]=count>>8;cmd[10]=block_number;cmd[11]=block_number>>8;
  s=0;for(j=0;j<12;j=j+2)begin s=s+cmd[j]+(cmd[j+1]<<8);s=(s&65535)+(s>>16);end
  cmd[12]=s;cmd[13]=s>>8;
  if($test$plusargs("BAD_CHECKSUM"))cmd[12]=cmd[12]^1;
  for(j=0;j<14;j=j+1)send(cmd[j]);
 end
endtask
task verify_checksum;
 input integer first,length;
 integer j,s;
 begin
  s=0;
  for(j=0;j<length+2;j=j+1) s=s+(received[first+j] << ((j%2)*8));
  while(s>65535)s=(s&65535)+(s>>16);
  if(received[first+length+2] !== (s&255) || received[first+length+3] !== (s>>8))
   $fatal(1,"Invalid device checksum at %0d",first);
 end
endtask
task verify_end;
 input integer first,code,actual;
 begin
  if(received[first]!==2 || received[first+1]!==10 || received[first+2]!==64 ||
     received[first+3] !== (code&255) || received[first+8] !== (actual&255) ||
     received[first+9] !== (actual>>8))$fatal(1,"Incorrect TU58 end packet");
  verify_checksum(first,10);
 end
endtask
initial begin
 repeat(3)@(negedge clk);reset=0;
 send_break=1;@(negedge clk);send_break=0;
 send(4);repeat(20)@(negedge clk);if(got!=0)$fatal(1,"INIT handshake completed early");
 send(4);wait_bytes(1);if(received[0]!==16)$fatal(1,"Missing CONTINUE");
 command_packet(2,0,6,512,0,0);wait_bytes(542);
 for(p=0;p<4;p=p+1)begin
  start=p*132;
  if(received[start]!==1 || received[start+1]!==128)$fatal(1,"Invalid data header");
  for(i=0;i<128;i=i+1)if(received[start+2+i]!==dut.cartridge[3072+p*128+i])$fatal(1,"Cartridge byte differs");
  verify_checksum(start,128);
 end
 verify_end(528,0,512);
 command_packet(2,0,511,600,0,0);wait_bytes(542);verify_end(528,-2,512);
 command_packet(2,0,512,1,0,0);wait_bytes(14);verify_end(0,-55,0);
 command_packet(2,2,0,1,0,0);wait_bytes(14);verify_end(0,-8,0);
 command_packet(2,1,0,1,0,0);wait_bytes(14);verify_end(0,-9,0);
 command_packet(3,0,0,1,0,0);wait_bytes(14);verify_end(0,-11,0);
 command_packet(63,0,0,0,0,0);wait_bytes(14);verify_end(0,-48,0);
 // Odd length, 128-byte addressing and per-byte MRSP handshaking.
 command_packet(2,0,24,3,128,8);wait_bytes(1);
 repeat(40)@(negedge clk);if(got!=1)$fatal(1,"MRSP sent without credit");
 for(i=2;i<=21;i=i+1)begin send(16);wait_bytes(i);end
 verify_checksum(0,3);verify_end(7,0,3);
 if(received[2]!==dut.cartridge[3072] || received[4]!==dut.cartridge[3074])$fatal(1,"Special addressing");
 send(16); // Final MRSP acknowledgement precedes the next command.
 // Receiver backpressure and XOFF must prevent delivery; CONTINUE resumes RSP.
 command_packet(0,0,0,0,0,0);send(19);repeat(40)@(negedge clk);
 if(got!=0)$fatal(1,"XOFF ignored");
 receive_enabled=0;send(16);repeat(40)@(negedge clk);if(got!=0)$fatal(1,"Disabled receiver");
 receive_enabled=1;wait_bytes(14);verify_end(0,0,0);
 if(received[12]!==8'h42 || received[13]!==8'h0a)$fatal(1,"Golden NOP checksum");
 // A break cancels an in-progress transfer and requires a new INIT pair.
 command_packet(2,0,0,512,0,0);wait_bytes(1);
 send_break=1;repeat(2)@(negedge clk);send_break=0;got=0;
 repeat(40)@(negedge clk);if(got!=0)$fatal(1,"Break did not abort");
 send(4);send(4);wait_bytes(1);if(received[0]!==16)$fatal(1,"Reinitialization failed");
 $display("PASS TU58 RSP packets, checksums, reads, errors, MRSP, XOFF, break");$finish;
end
initial begin #2000000;$fatal(1,"TU58 unit watchdog");end
endmodule
