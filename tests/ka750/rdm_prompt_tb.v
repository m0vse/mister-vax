`timescale 1ns/1ps
// Cold boot of the unchanged RDM ROM on corrected 8085 RTL and UARTs.
// Behavioral ROM/RAM and specified board inputs; no CPU state injection.
module rdm_prompt_tb;
reg clk=0,reset_n=0;
always #5 clk=~clk;
wire [15:0] bus_addr,stack_wr_addr,cpu_pc,cpu_sp;
wire [7:0] bus_data_out,stack_wr_data_lo,stack_wr_data_hi,io_port,io_data_out;
reg [7:0] bus_data_in=0;
reg bus_ready=0;
wire bus_rd,bus_wr,stack_wr,io_rd,io_wr;
wire [7:0] cpu_a,cpu_b,cpu_c,cpu_d,cpu_e,cpu_h,cpu_l;
wire cpu_halted,cpu_inte,cpu_flag_z,cpu_flag_c,cpu_mask_55,cpu_mask_65,cpu_mask_75,cpu_rst75_pending,cpu_sod;
reg [7:0] mem [0:65535];
integer i, cycles=0, maintenance_writes=0;
wire [3:0] tx_valid, tx_irq, rx_irq, rx_enabled;
wire [7:0] tx_data[0:3];
reg [3:0] rx_valid=0;
reg [7:0] rx_data[0:3];
wire [7:0] mode[0:3], command[0:3];
wire uart_selected=bus_addr>=16'hf808 && bus_addr<=16'hf80f;
wire [1:0] channel=bus_addr[2:1];
reg ctrl_d_sent=0;
integer enabled_cycles=0, prompt_count=0, irq_count=0, send_index=0, send_delay=0;
reg [7:0] host_command[0:4];
reg [39:0] tail=0;
integer trace_file=0,trace_count=0;
reg[4095:0] trace_path;
initial if($value$plusargs("TRACE=%s",trace_path))trace_file=$fopen(trace_path,"w");
wire [31:0] tx_data_packed, modes_packed, commands_packed;
wire [7:0] uart_read_data;
ka750_rdm_uart_bank uart(.clk(clk),.reset(!reset_n),.select(uart_selected),
 .rd(bus_rd),.wr(bus_wr),.address(bus_addr[2:0]),.data_in(bus_data_out),.data_out(uart_read_data),
 .cts(4'h7),.dsr(4'h7),.rx_valid(rx_valid),.rx_data({rx_data[3],rx_data[2],rx_data[1],rx_data[0]}),
 .tx_ready(4'hf),.rx_parity_error(4'h0),.rx_framing_error(4'h0),.rx_break(4'h0),
 .rx_enabled(rx_enabled),.tx_valid(tx_valid),.tx_data(tx_data_packed),
 .tx_irq(tx_irq),.rx_irq(rx_irq),.dtr(),.rts(),.modes(modes_packed),.commands(commands_packed));
genvar u;generate for(u=0;u<4;u=u+1)begin
 assign tx_data[u]=tx_data_packed[u*8+:8];
 assign mode[u]=modes_packed[u*8+:8];assign command[u]=commands_packed[u*8+:8];
end endgenerate
wire [3:0] uart_irq=tx_irq|rx_irq;
wire int_req=uart_irq[0]||uart_irq[1]||uart_irq[3];
wire [15:0] int_vector=uart_irq[0]?16'h0010:uart_irq[1]?16'h0018:16'h0008;
wire int_ack, int_ack_trap;
reg checksum_done=0, pattern_low=0, pattern_high=0;
reg [7:0] dcs_control=0,cmi_control=0,maintenance_control=0,rd_control=0;
reg [4095:0] rom_path;
wire [1:0] fp_boot, fp_start, lrd;
wire fp_lock, pb_init_l;
vax750_panel_controls panel(.boot_position(2'd0),.action_position(2'd0),.key_position(3'd0),
 .reset_button(1'b0),.power_good(1'b1),.fp_boot_h(fp_boot),.fp_start_h(fp_start),.lrd_h(lrd),
 .fp_lock_h(fp_lock),.pb_init_l(pb_init_l),.power_on(),.remote_enabled());
    // Pinned upstream FSM core; its stack port carries two addressed bytes.
    i8085_cpu cpu (
        .clk(clk), .reset_n(reset_n),
        .bus_addr(bus_addr), .bus_data_out(bus_data_out),
        .bus_rd(bus_rd), .bus_wr(bus_wr),
        .bus_data_in(bus_data_in), .bus_ready(bus_ready),
        .stack_wr_addr(stack_wr_addr),
        .stack_wr_data_lo(stack_wr_data_lo),
        .stack_wr_data_hi(stack_wr_data_hi),
        .stack_wr(stack_wr),
        .io_port(io_port), .io_data_out(io_data_out),
        .io_data_in(8'h00), .io_rd(io_rd), .io_wr(io_wr),
        .rom_bank(), .ram_bank(),
        .int_req(int_req), .int_vector(int_vector), .int_is_trap(1'b0), .int_ack(int_ack), .int_ack_trap(int_ack_trap),
        .rst75_level(1'b0), .sid(1'b0), .rst55_level(1'b0), .rst65_level(uart_irq[2]),
        .pc(cpu_pc), .sp(cpu_sp),
        .reg_a(cpu_a), .reg_b(cpu_b), .reg_c(cpu_c),
        .reg_d(cpu_d), .reg_e(cpu_e), .reg_h(cpu_h), .reg_l(cpu_l),
        .halted(cpu_halted), .inte(cpu_inte),
        .flag_z(cpu_flag_z), .flag_c(cpu_flag_c),
        .mask_55(cpu_mask_55), .mask_65(cpu_mask_65), .mask_75(cpu_mask_75),
        .rst75_pending(cpu_rst75_pending), .sod(cpu_sod)
    );


initial begin
 for(i=0;i<65536;i=i+1) mem[i]=8'hxx;
 if(!$value$plusargs("ROM=%s",rom_path))$fatal(1,"Missing ROM path");
 $readmemh(rom_path,mem,0,8191);
 host_command[0]="S";host_command[1]="H";host_command[2]="/";host_command[3]="V";host_command[4]=8'h0d;
 for(i=0;i<4;i=i+1)rx_data[i]=0;
 for(i=32768;i<47104;i=i+1)mem[i]=8'ha5;
 repeat(5) @(negedge clk);reset_n=1;
end
always @(posedge clk)if(reset_n)begin
 cycles<=cycles+1;

 bus_ready<=bus_rd;
 if(trace_file && ctrl_d_sent && cpu.fsm_state==13 && trace_count<10000)begin
 $fdisplay(trace_file,"%h %h A=%h BC=%h%h DE=%h%h HL=%h%h SP=%h Z=%b C=%b IE=%b",cpu_pc,cpu.fetched_op,cpu_a,cpu_b,cpu_c,cpu_d,cpu_e,cpu_h,cpu_l,cpu_sp,cpu_flag_z,cpu_flag_c,cpu_inte);trace_count<=trace_count+1;
 end
 if(bus_rd) begin
  if(uart_selected && !bus_addr[0])$display("UART READ %h=%h PC=%h",bus_addr,uart_read_data,cpu_pc);
  if(uart_selected) bus_data_in<=uart_read_data;
  else if(bus_addr<16'h2000 || (bus_addr>=16'h8000 && bus_addr<16'hb800))bus_data_in<=mem[bus_addr];
  else if(bus_addr==16'hf821)bus_data_in<={fp_lock,pb_init_l,3'b111,rd_control[2:0]};
  else if(bus_addr==16'hf806)bus_data_in<=8'h02; // Idle DPM: no active trap, no CMI transaction.
  else if(bus_addr==16'hf820)bus_data_in<={lrd,2'b00,fp_start,fp_boot};
  else if(bus_addr==16'hf827)bus_data_in<={~dcs_control[5],~dcs_control[6],6'b0};
  else if(bus_addr>=16'hf822 && bus_addr<=16'hf825)bus_data_in<=0; // Static DPM address inputs.
  else $fatal(1,"Unmapped read %h PC=%h",bus_addr,cpu_pc);
 end
 if(bus_wr)begin
  if(bus_addr>=16'h8000 && bus_addr<16'hb800)mem[bus_addr]<=bus_data_out;
  else if(uart_selected)begin if(channel!=3)$display("UART WR %h=%h PC=%h",bus_addr,bus_data_out,cpu_pc);$fflush();end
  else if(bus_addr==16'hf81e || bus_addr==16'hf81d || bus_addr==16'hf81c || bus_addr==16'hf802)begin
   maintenance_writes<=maintenance_writes+1;
   $display("CONTROL WR %h=%h",bus_addr,bus_data_out);
   case(bus_addr)
    16'hf81e:rd_control<=bus_data_out;
    16'hf81d:maintenance_control<=bus_data_out;
    16'hf81c:cmi_control<=bus_data_out;
    16'hf802:dcs_control<=bus_data_out;
   endcase
  end
  else $fatal(1,"Unmapped write %h pc=%h",bus_addr,cpu_pc);
 end
 if(stack_wr)begin
  if((^stack_wr_addr)===1'bx)$fatal(1,"Unknown stack address");
  if(stack_wr_addr<16'h8000 || stack_wr_addr>=16'hb7ff)$fatal(1,"Bad stack %h",stack_wr_addr);
  mem[stack_wr_addr]<=stack_wr_data_lo;mem[stack_wr_addr+1]<=stack_wr_data_hi;
 end
 if(io_rd || io_wr)$fatal(1,"Unexpected port I/O before milestone");
 if(cpu_pc==16'h0076)checksum_done<=1;
 if(cpu_pc==16'h0080)pattern_low<=1;
 if(cpu_pc==16'h008a)pattern_high<=1;
 rx_valid<=0;
 if(int_ack)irq_count<=irq_count+1;
 if(rx_enabled[1] && !ctrl_d_sent)begin
  enabled_cycles<=enabled_cycles+1;
  if(enabled_cycles==20000)begin rx_valid[1]<=1;rx_data[1]<=8'h04;ctrl_d_sent<=1;$display("SEND CTRL/D PC=%h",cpu_pc);end
 end
 if(prompt_count==1 && send_index<5 && rx_enabled[1] && !rx_irq[1])begin
  send_delay<=send_delay+1;
  if(send_delay==1023)begin
   rx_valid[1]<=1;rx_data[1]<=host_command[send_index];
   $display("HOST %02h",host_command[send_index]);send_index<=send_index+1;send_delay<=0;
  end
 end
 if(tx_valid[1])begin
  $display("TERM %02h",tx_data[1]);
  tail<={tail[31:0],tx_data[1]};
  if({tail[31:0],tx_data[1]}==40'h52444d3e20)begin
   if(!checksum_done || !pattern_low || !pattern_high || mem[16'h8000]!==0 || irq_count==0)$fatal(1,"Prompt without healthy startup");
   prompt_count<=prompt_count+1;
   if(prompt_count==1)begin
    if(send_index!=5)$fatal(1,"Second prompt before command submitted");
    $display("PASS ORIGINAL RDM CONSOLE cycles=%0d irq=%0d prompts=2",cycles,irq_count);$finish;
   end
   $display("Original RDM prompt reached; submit SH/V");
  end
 end
 if(cycles>40000000)$fatal(1,"Timeout PC=%h",cpu_pc);
end
endmodule
