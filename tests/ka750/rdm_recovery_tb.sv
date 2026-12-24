`timescale 1ns/1ps
// Memory-controller unit stimulus at the real 8085 bus boundary. The native
// monitor regression separately executes the CPU rather than forcing its bus.
module rdm_recovery_tb;
reg clk=0,reset=1,rd=0,wr=0,rx_valid=0;
reg cpu_tape_select=0,cpu_tape_reset=1,cpu_tape_tx_valid=0,cpu_tape_rx_ready=0;
wire cpu_tape_rx_valid;
wire [7:0] cpu_tape_rx_data;
reg [15:0] address=0;
reg [7:0] data=0;
reg [7:0] machine_read=8'h5a;
reg maintenance_clock_stopped=1;
always #5 clk=~clk;
mister_rdm_system #(.MAINTENANCE_RECOVERY_CYCLES(16),.RUN_POLL_CYCLES(32),
 .FORCED_RUN_CYCLES(48),.TAPE_CHARACTER_CYCLES(2),.TAPE_TURNAROUND_CYCLES(4)) dut(
 .clk(clk),.reset(reset),.panel_boot(2'b11),.panel_start(2'b11),.panel_lrd(2'b10),
 .panel_lock(1'b0),.panel_init_l(1'b1),.parity_error(1'b0),.cpu_running(1'b0),
 .maintenance_clock_stopped(maintenance_clock_stopped),
 .machine_read(machine_read),.terminal_rx_data(8'h41),.terminal_rx_valid(rx_valid),.terminal_tx_ready(1'b1),
 .media_request(),.media_address(),.media_data(8'b0),.media_ready(1'b1),.cartridge_present(1'b1),
 .cpu_tape_select(cpu_tape_select),.cpu_tape_reset(cpu_tape_reset),.cpu_tape_tx_valid(cpu_tape_tx_valid),
 .cpu_tape_tx_data(8'h04),.cpu_tape_rx_ready(cpu_tape_rx_ready),
 .cpu_tape_rx_valid(cpu_tape_rx_valid),.cpu_tape_rx_data(cpu_tape_rx_data));
task tick;begin @(negedge clk);end endtask
task write_byte(input [15:0] a,input [7:0] d);
 begin address=a;data=d;wr=1;tick;wr=0;end
endtask
integer ticks,replies;
initial begin
 force dut.bus_addr=address;force dut.bus_data_out=data;
 force dut.bus_rd=rd;force dut.bus_wr=wr;
 force dut.stack_wr=1'b0;force dut.io_rd=1'b0;force dut.io_wr=1'b0;
 repeat(4)tick;reset=0;tick;
 // A pulse-only read must survive after the request drops, without a second
 // request, and return exactly one reply after the synchronous ROM pipeline.
 address=0;rd=1;tick;rd=0;replies=0;
 repeat(5)begin tick;if(dut.bus_ready)begin replies=replies+1;
  if(dut.bus_data_in!==8'h3e)$fatal(1,"Wrong original ROM byte");end end
 if(replies!=1)$fatal(1,"ROM reply count %0d",replies);
 // Configure local 8251 and give it one received byte.
 write_byte(16'hf80b,8'h4e);tick;write_byte(16'hf80b,8'h37);tick;
 rx_valid=1;tick;rx_valid=0;
 if(!dut.rx_irq[1])$fatal(1,"Local UART did not receive test byte");
 // A maintenance write delays the next CPU read, even though bus_rd pulses
 // only once. UART read side effects must wait with the read completion.
 write_byte(16'hf81d,8'h05);
 address=16'hf80a;rd=1;tick;rd=0;ticks=0;replies=0;
 while(!dut.bus_ready)begin
  if(dut.maintenance_recovery!=0 && !dut.rx_irq[1])$fatal(1,"UART consumed during wait states");
  tick;ticks=ticks+1;
  if(ticks>20)$fatal(1,"Maintenance recovery lost pending read");
 end
 if(ticks<15 || dut.bus_data_in!==8'h41 || dut.rx_irq[1])$fatal(1,"Delayed UART reply/consume failed");
 repeat(5)begin tick;if(dut.bus_ready)replies=replies+1;end
 if(replies!=0)$fatal(1,"Pending read replied more than once");
 // Running DCS polling must sample after the scaled VAX clock has had
 // time to progress. A stopped request returns without this extra delay.
 address=16'hf827;machine_read=8'h05;rd=1;tick;rd=0;
 repeat(12)begin tick;if(dut.bus_ready)$fatal(1,"Premature running DCS poll");end
 machine_read=8'hc6;ticks=0;
 while(!dut.bus_ready)begin tick;ticks=ticks+1;if(ticks>32)$fatal(1,"Lost DCS poll");end
 if(dut.bus_data_in!==8'hc6)$fatal(1,"DCS poll did not sample live result");
 tick;rd=1;tick;rd=0;ticks=0;
 while(!dut.bus_ready)begin tick;ticks=ticks+1;if(ticks>3)$fatal(1,"Stopped DCS poll delayed");end
 if(dut.bus_data_in!==8'hc6)$fatal(1,"Stopped DCS poll reply mismatch");
 tick;write_byte(16'hf802,8'h98);
 address=16'hf827;rd=1;tick;rd=0;
 repeat(4)begin tick;if(dut.bus_ready)$fatal(1,"Forced run released on the original stopped state");end
 maintenance_clock_stopped=0;
 repeat(19)begin tick;if(dut.bus_ready)$fatal(1,"Forced run released while the VAX was still running");end
 maintenance_clock_stopped=1;ticks=0;
 while(!dut.bus_ready)begin tick;ticks=ticks+1;if(ticks>4)$fatal(1,"Forced run did not release after VAX stop");end
 tick;write_byte(16'hf802,8'h98);
 address=16'hf827;rd=1;tick;rd=0;ticks=0;
 while(!dut.bus_ready)begin tick;ticks=ticks+1;if(ticks>49)$fatal(1,"Forced run timed out without releasing the 8085");end
 if(ticks<46)$fatal(1,"Forced run timed out before its budget");
 // Switching the physical cartridge to the CPU keeps the same TU58 protocol
 // engine accessible while the RDM CPU and UARTs are held in reset.
 cpu_tape_select=1;reset=1;tick;cpu_tape_reset=0;tick;
 cpu_tape_tx_valid=1;tick;cpu_tape_tx_valid=0;tick;
 cpu_tape_tx_valid=1;tick;cpu_tape_tx_valid=0;
 repeat(8)tick;
 if(!cpu_tape_rx_valid || cpu_tape_rx_data!==8'h10)$fatal(1,"CPU TU58 INIT did not return CONTINUE");
 repeat(3)tick;if(!cpu_tape_rx_valid)$fatal(1,"CPU tape response lost under backpressure");
 cpu_tape_rx_ready=1;tick;cpu_tape_rx_ready=0;tick;
 if(cpu_tape_rx_valid)$fatal(1,"CPU tape response repeated after acknowledgement");
 $display("PASS synchronous ROM, maintenance wait states, one-shot pending reply and UART consumption");$finish;
end
initial begin #10000;$fatal(1,"Recovery unit timeout");end
endmodule
