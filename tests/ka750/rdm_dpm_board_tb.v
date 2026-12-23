`timescale 1ns/1ps
module rdm_dpm_board_tb;
reg clk=0,reset=1,write=0;
reg [15:0] address=0;reg [7:0] write_data=0;
wire [7:0] read_data;wire read_valid,write_valid,parity_error;
always #5 clk=~clk;
rdm_dpm_board dut(.*);
task deposit;
 input [15:0] addr; input [7:0] value;
 begin @(negedge clk);address=addr;write_data=value;write=1;
 #1;if(!write_valid)$fatal(1,"Register write not decoded");
 @(negedge clk);write=0;end
endtask
task clock_readback;
 input [7:0] value,expected;
 begin
  deposit(16'hf802,value | 8'h02);address=16'hf827;#1;
  if(!read_valid || (read_data&8'hc0)!==expected)$fatal(1,"F827 clock readback %h",read_data);
 end
endtask
initial begin
 repeat(5)@(negedge clk);reset=0;
 deposit(16'hf81e,8'h40); // Keep the DPM microsequencer initialized.
 clock_readback(8'h60,8'hc0);
 clock_readback(8'ha0,8'h80);
 clock_readback(8'hc0,8'h40);
 clock_readback(8'h80,8'h00);
 deposit(16'hf804,8'h34);deposit(16'hf805,8'h12);deposit(16'hf802,8'he0);
 address=16'hf824;#1;if(read_data!==8'h34)$fatal(1,"Address low %h",read_data);
 address=16'hf825;#1;if(read_data[5:0]!==6'h12)$fatal(1,"Address high %h",read_data);
 address=16'hf807;#1;if(read_valid || write_valid)$fatal(1,"Unmapped register accepted");
 $display("PASS native RDM DPM register decode, clock polarity and address drivers");$finish;
end
endmodule
