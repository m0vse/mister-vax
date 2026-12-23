`timescale 1ns/1ps
module rdm_uart_bank_tb;
reg clk=0,reset=1,select=1,rd=0,wr=0;always #5 clk=~clk;
reg[2:0]address=0;reg[7:0]data_in=0;
reg[3:0]rx_valid=0,tx_ready=0;
reg[31:0]rx_data=32'h43424140;
wire[7:0]data_out;wire[3:0]rx_enabled,tx_valid,tx_irq,rx_irq,dtr,rts;
wire[31:0]tx_data,modes,commands;
ka750_rdm_uart_bank dut(.clk(clk),.reset(reset),.select(select),.rd(rd),.wr(wr),
 .address(address),.data_in(data_in),.data_out(data_out),.cts(4'hf),.dsr(4'hf),
 .rx_valid(rx_valid),.rx_data(rx_data),.tx_ready(tx_ready),
 .rx_parity_error(4'h0),.rx_framing_error(4'h0),.rx_break(4'h0),
 .rx_enabled(rx_enabled),.tx_valid(tx_valid),.tx_data(tx_data),.tx_irq(tx_irq),.rx_irq(rx_irq),
 .dtr(dtr),.rts(rts),.modes(modes),.commands(commands));
task write;input[2:0]addr;input[7:0]value;
 begin @(negedge clk);address=addr;data_in=value;wr=1;@(negedge clk);wr=0;end
endtask
integer c;
initial begin
 repeat(3)@(negedge clk);reset=0;
 for(c=0;c<4;c=c+1)begin write(c*2+1,'h6e);write(c*2+1,'h27);end
 if(modes!==32'h6e6e6e6e || commands!==32'h27272727)$fatal(1,"UART register alias");
 @(negedge clk);rx_valid=15;@(negedge clk);rx_valid=0;
 if(rx_irq!==15)$fatal(1,"UART bank RX");
 for(c=0;c<4;c=c+1)begin
  address=c*2;#1;if(data_out!==(8'h40+c))$fatal(1,"Wrong UART RX channel");
  @(negedge clk);rd=1;@(negedge clk);rd=0;
  if(rx_irq!==((4'hf << (c+1))&4'hf))$fatal(1,"RX read cleared another channel");
  write(c*2,8'h60+c);repeat(2)@(negedge clk);
 end
 if(tx_valid!==15 || tx_data!==32'h63626160)$fatal(1,"Wrong UART TX channel");
 select=0;write(1,'h40);if(modes!==32'h6e6e6e6e)$fatal(1,"Deselected write took effect");
 $display("PASS four RDM UART address pairs, independent RX/TX and chip select");$finish;
end
endmodule
