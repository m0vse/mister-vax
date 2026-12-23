`timescale 1ns/1ps
module rdm_uart_tb;
reg clk=0,reset=1;always #5 clk=~clk;
reg rd=0,wr=0,control=1,cts=1,dsr=1,rx_valid=0,tx_ready=0;
reg [7:0] data_in=0,rx_data=0;
reg pe=0,fe=0,brk=0;
wire [7:0] data_out,tx_data,mode,command;
wire tx_valid,tx_irq,rx_irq,rx_enabled,dtr,rts;
ka750_rdm_uart8251 dut(.clk(clk),.reset(reset),.rd(rd),.wr(wr),.control(control),
 .data_in(data_in),.data_out(data_out),.cts(cts),.dsr(dsr),
 .rx_valid(rx_valid),.rx_data(rx_data),.rx_parity_error(pe),.rx_framing_error(fe),.rx_break(brk),
 .rx_enabled(rx_enabled),.tx_valid(tx_valid),.tx_data(tx_data),.tx_ready(tx_ready),
 .tx_irq(tx_irq),.rx_irq(rx_irq),.dtr(dtr),.rts(rts),.mode(mode),.command(command));
task write;
 input ctl;input[7:0]value;
 begin @(negedge clk);control=ctl;data_in=value;wr=1;@(negedge clk);wr=0;end
endtask
task receive;
 input[7:0]value;
 begin @(negedge clk);rx_data=value;rx_valid=1;@(negedge clk);rx_valid=0;end
endtask
initial begin
 repeat(3)@(negedge clk);reset=0;
 // The actual RDM ROM's reset/mode sequence.
 write(1,0);write(1,0);write(1,0);write(1,'h40);write(1,'h6e);
 if(mode!=='h6e || command!==0 || rx_enabled || tx_irq)$fatal(1,"UART initialization");
 write(1,'h27);
 if(!rx_enabled || !tx_irq || !dtr || !rts || data_out!==8'h85)$fatal(1,"UART command/status %h",data_out);
 write(0,'h41);repeat(2)@(negedge clk);
 if(!tx_valid || tx_data!==8'h41 || !tx_irq)$fatal(1,"UART first shift byte");
 write(0,'h42);control=1;#1;
 if(tx_irq || data_out[0] || data_out[2])$fatal(1,"UART full buffers");
 cts=0;tx_ready=1;repeat(2)@(negedge clk);
 if(tx_valid || tx_irq)$fatal(1,"CTS ignored");
 cts=1;@(negedge clk);
 if(!tx_valid || tx_data!==8'h42)$fatal(1,"UART second byte ordering");
 @(negedge clk);control=1;#1;
 if(tx_valid || !data_out[2])$fatal(1,"UART drain");
 tx_ready=0;
 // Overrun is sticky; data read clears only RxRDY.
 pe=1;fe=1;receive('h51);pe=0;fe=0;receive('h52);control=1;#1;
 if(!rx_irq || data_out[5:3]!==3'b111)$fatal(1,"UART RX errors %h",data_out);
 @(negedge clk);control=0;rd=1;#1;
 if(data_out!==8'h52)$fatal(1,"UART RX byte");
 @(negedge clk);rd=0;control=1;#1;
 if(rx_irq || !data_out[4])$fatal(1,"RX read cleared errors");
 write(1,'h37);#1;if(data_out[5:3]!==0)$fatal(1,"Error reset");
 write(1,0);receive('h61);#1;if(rx_irq)$fatal(1,"Disabled RX accepted byte");
 // TxRDY status differs from its pin: CTS/TxEN gate the pin, not the empty bit.
 control=1;#1;if(tx_irq || !data_out[0])$fatal(1,"TxRDY status/pin distinction");
 write(1,'h40);#1;if(mode!==0 || command!==0 || tx_valid || rx_irq)$fatal(1,"Internal reset");
 $display("PASS RDM 8251 mode/reset, command, two TX buffers, CTS, RX errors and interrupts");$finish;
end
endmodule
