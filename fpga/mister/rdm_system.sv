// Original KC750 firmware on corrected 8085 RTL. All storage/serial/bus
// interfaces use clk; the CPU's stack port writes independent even/odd banks.
module mister_rdm_system #(parameter TAPE_CHARACTER_CYCLES=13021,TAPE_TURNAROUND_CYCLES=52084,
 parameter MAINTENANCE_RECOVERY_CYCLES=256,RUN_POLL_CYCLES=1024,FORCED_RUN_CYCLES=4096,
 parameter PARITY_SCAN_CYCLES=2097152,CMI_RECOVERY_CYCLES=4096)(
 input clk,reset,input [1:0] panel_boot,panel_start,panel_lrd,
 input panel_lock,panel_init_l,parity_error,cpu_running,maintenance_clock_stopped,
 output [15:0] address,output [7:0] write_data,output write,
 input [7:0] machine_read,
 input [7:0] terminal_rx_data,input terminal_rx_valid,terminal_tx_ready,
 output reg terminal_rx_toggle=0,terminal_tx_toggle=0,output reg [7:0] terminal_tx_data=0,
 output media_request,output [17:0] media_address,input [7:0] media_data,input media_ready,
 input cartridge_present,output tape_error,output [15:0] tape_reads,output tape_motion,
 input cpu_tape_select,cpu_tape_reset,cpu_tape_tx_valid,cpu_tape_rx_ready,
 input [7:0] cpu_tape_tx_data,
 output cpu_tape_rx_valid,output [7:0] cpu_tape_rx_data,
 output [15:0] debug_pc,output reg fault=0);
wire [15:0] bus_addr,stack_wr_addr,cpu_pc,cpu_sp;
wire [7:0] bus_data_out,stack_wr_data_lo,stack_wr_data_hi,io_port,io_data_out;
reg [7:0] bus_data_in=0;reg bus_ready=0;reg read_pending=0;
// The MiSTer VAX oscillator is divided by 16 for sampled-state operation.
// Wait states on the next CPU read preserve maintenance control levels long
// enough for SAC stepping. UART character transfers retain their own timing.
localparam integer POLL_RECOVERY_MAX=MAINTENANCE_RECOVERY_CYCLES>RUN_POLL_CYCLES ?
                                    MAINTENANCE_RECOVERY_CYCLES : RUN_POLL_CYCLES;
localparam integer RUN_RECOVERY_MAX=FORCED_RUN_CYCLES>POLL_RECOVERY_MAX ?
                                   FORCED_RUN_CYCLES : POLL_RECOVERY_MAX;
localparam integer CMI_RECOVERY_MAX=CMI_RECOVERY_CYCLES>RUN_RECOVERY_MAX ?
                                   CMI_RECOVERY_CYCLES : RUN_RECOVERY_MAX;
localparam integer RECOVERY_MAX=PARITY_SCAN_CYCLES>CMI_RECOVERY_MAX ?
                               PARITY_SCAN_CYCLES : CMI_RECOVERY_MAX;
reg [$clog2(RECOVERY_MAX+2)-1:0] maintenance_recovery=0;
reg forced_run=0,forced_run_seen_clock=0;
reg address_match_run=0;
// ECKAC4 lines 222-232 poll for a stop with a finite watchdog.
// Give an address-match run eight divided oscillator periods per
// firmware read, releasing immediately when the VAX actually stops.
reg [6:0] match_read_phase=0;
reg [7:0] rd_control=0;
wire bus_rd,bus_wr,stack_wr,io_rd,io_wr;
wire start_forced_run=bus_wr && bus_addr==16'hf802 && bus_data_out[7] &&
                      bus_data_out[6:5]==0 && bus_data_out[4];
reg parity_scan_armed=0;
wire start_parity_scan=parity_scan_armed && bus_wr && bus_addr==16'hf81e &&
                      (bus_data_out[6] && bus_data_out[3]);
// While the divided VAX clock runs to a maintenance breakpoint, pace
// firmware reads so an 8085 delay loop still spans the VAX operation.
wire match_read_ready=!(address_match_run && rd_control[3]) || maintenance_clock_stopped || match_read_phase==0;
wire reply_ready=read_pending && maintenance_recovery==0 && match_read_ready;
wire [7:0] cpu_a,cpu_b,cpu_c,cpu_d,cpu_e,cpu_h,cpu_l;
wire cpu_halted,cpu_inte,cpu_flag_z,cpu_flag_c,cpu_mask_55,cpu_mask_65,cpu_mask_75,cpu_rst75_pending,cpu_sod;
wire [3:0] tx_valid,tx_irq,rx_irq,rx_enabled;
wire [31:0] tx_data,modes,commands;
wire uart_selected=bus_addr>=16'hf808 && bus_addr<=16'hf80f;
wire [7:0] uart_read;
wire tape_valid;wire [7:0] tape_data;
assign cpu_tape_rx_valid=cpu_tape_select && tape_valid;
assign cpu_tape_rx_data=tape_data;
wire local_receive=terminal_rx_valid && rx_enabled[1] && !rx_irq[1];
wire [3:0] uart_irq=tx_irq|rx_irq;
wire int_req=uart_irq[0]||uart_irq[1]||uart_irq[3];
wire [15:0] int_vector=uart_irq[0]?16'h0010:uart_irq[1]?16'h0018:16'h0008;
wire int_ack,int_ack_trap;
assign address=bus_addr;assign write_data=bus_data_out;
assign write=bus_wr && bus_addr>=16'hf800 && !uart_selected;
assign debug_pc=cpu_pc;
(* ramstyle="M10K" *) reg [7:0] rom[0:8191];
(* ramstyle="M10K" *) reg [7:0] ram_even[0:7167],ram_odd[0:7167];
initial begin $readmemh("rdm/RDM.mem",rom);end
reg [7:0] rom_q,even_q,odd_q;
always @(posedge clk)begin
 rom_q<=rom[bus_addr[12:0]];
 even_q<=ram_even[bus_addr[13:1]];odd_q<=ram_odd[bus_addr[13:1]];
 if(stack_wr && stack_wr_addr>=16'h8000 && stack_wr_addr<16'hb7ff)begin
  if(!stack_wr_addr[0])begin
   ram_even[stack_wr_addr[13:1]]<=stack_wr_data_lo;
   ram_odd[stack_wr_addr[13:1]]<=stack_wr_data_hi;
  end else begin
   ram_odd[stack_wr_addr[13:1]]<=stack_wr_data_lo;
   ram_even[stack_wr_addr[13:1]+1'b1]<=stack_wr_data_hi;
  end
 end else if(bus_wr && bus_addr>=16'h8000 && bus_addr<16'hb800)begin
  if(bus_addr[0])ram_odd[bus_addr[13:1]]<=bus_data_out;
  else ram_even[bus_addr[13:1]]<=bus_data_out;
 end
end
ka750_rdm_uart_bank uart(.clk(clk),.reset(reset),.select(uart_selected),
 .rd(reply_ready),.wr(bus_wr),.address(bus_addr[2:0]),.data_in(bus_data_out),.data_out(uart_read),
 .cts(4'h7),.dsr(4'h7),.rx_valid({1'b0,!cpu_tape_select && tape_valid && rx_enabled[2],local_receive,1'b0}),
 .rx_data({8'b0,tape_data,terminal_rx_data,8'b0}),
 .tx_ready({1'b1,1'b1,terminal_tx_ready,1'b1}),
 .rx_parity_error(4'b0),.rx_framing_error(4'b0),.rx_break(4'b0),
 .rx_enabled(rx_enabled),.tx_valid(tx_valid),.tx_data(tx_data),.tx_irq(tx_irq),.rx_irq(rx_irq),
 .dtr(),.rts(),.modes(modes),.commands(commands));
mister_tu58 #(.CHARACTER_CYCLES(TAPE_CHARACTER_CYCLES),.TURNAROUND_CYCLES(TAPE_TURNAROUND_CYCLES)) tape(
 .clk(clk),.reset(cpu_tape_reset || (!cpu_tape_select && reset)),
 .send_break(!cpu_tape_select && commands[19]),
 .host_valid(cpu_tape_select ? cpu_tape_tx_valid : tx_valid[2]),
 .host_data(cpu_tape_select ? cpu_tape_tx_data : tx_data[23:16]),
 .device_valid(tape_valid),.device_data(tape_data),.device_ready(cpu_tape_select ? cpu_tape_rx_ready : rx_enabled[2]),
 .present(cartridge_present),.media_address(media_address),.media_data(media_data),.media_request(media_request),.media_ready(media_ready),
 .protocol_error(tape_error),.read_commands(tape_reads),.tape_motion(tape_motion));
wire reset_n=!reset;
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
        .rst75_level(rx_irq[2]), .sid(1'b0), .rst55_level(1'b0), .rst65_level(tx_irq[2]),
        .pc(cpu_pc), .sp(cpu_sp),
        .reg_a(cpu_a), .reg_b(cpu_b), .reg_c(cpu_c),
        .reg_d(cpu_d), .reg_e(cpu_e), .reg_h(cpu_h), .reg_l(cpu_l),
        .halted(cpu_halted), .inte(cpu_inte),
        .flag_z(cpu_flag_z), .flag_c(cpu_flag_c),
        .mask_55(cpu_mask_55), .mask_65(cpu_mask_65), .mask_75(cpu_mask_75),
        .rst75_pending(cpu_rst75_pending), .sod(cpu_sod)
    );// The CPU pulses bus_rd once, then holds its address while waiting. Reply
// after the synchronous memory output is valid, even after bus_rd drops.
always @(posedge clk)begin
 if(reset)begin
  bus_ready<=0;read_pending<=0;maintenance_recovery<=0;forced_run<=0;forced_run_seen_clock<=0;
  address_match_run<=0;match_read_phase<=0;
  terminal_rx_toggle<=0;terminal_tx_toggle<=0;fault<=0;rd_control<=0;parity_scan_armed<=0;
 end else begin
  match_read_phase<=match_read_phase+1'b1;
  if(bus_wr && bus_addr==16'hf802)begin
   parity_scan_armed<=bus_data_out[7:3]==5'b11111;
   address_match_run<=(bus_data_out[7:5]==0) && bus_data_out[0];
  end
  // ECKAB DA/DB starts a forced DCS run by writing uADINH, PARSTP and
  // PARCHK before its next FETCH. Preserve time for the slower VAX to
  // execute that sequence before the 8085 changes the DCS pointer.
  // ECKAB 0DC waits in firmware for a full CCS scan. Apply the same
  // real B-clock completion handshake before its shortened 8085 wait
  // loop can take DC LOW away from the divided VAX clock.
  if(start_forced_run || start_parity_scan)begin
   maintenance_recovery<=start_parity_scan ? PARITY_SCAN_CYCLES : FORCED_RUN_CYCLES;
   forced_run<=1;forced_run_seen_clock<=0;
  end else if(forced_run)begin
   if(!maintenance_clock_stopped)forced_run_seen_clock<=1;
   if((forced_run_seen_clock && maintenance_clock_stopped) || maintenance_recovery<=1)begin
    maintenance_recovery<=0;forced_run<=0;
   end else maintenance_recovery<=maintenance_recovery-1'b1;
  // ECKAC 075 writes GO and then stops the CPU clock. Leave enough
  // divided B-clock cycles for the reply or the CMI timeout first.
  end else if(bus_wr && bus_addr==16'hf81c && bus_data_out[3])
   maintenance_recovery<=CMI_RECOVERY_CYCLES;
  else if(bus_wr && bus_addr>=16'hf800 && !uart_selected)maintenance_recovery<=MAINTENANCE_RECOVERY_CYCLES;
  // ECKAA BURST CLOCK (listing p.196) treats two identical running DCS
  // address reads as a hung M clock. The 8085 RTL executes much faster than
  // the divided VAX oscillator. Allow a real MIC prefetch cycle to finish
  // before completing a running-address poll, sampling the actual bus then.
  else if(bus_rd && bus_addr==16'hf827 && machine_read[7:6]==0)
   maintenance_recovery<=RUN_POLL_CYCLES;
  else if(maintenance_recovery!=0)maintenance_recovery<=maintenance_recovery-1'b1;
  read_pending<=bus_rd || (read_pending && !reply_ready);bus_ready<=reply_ready;
  if(reply_ready)begin
   if(bus_addr<16'h2000)bus_data_in<=rom_q;
   else if(bus_addr>=16'h8000 && bus_addr<16'hb800)bus_data_in<=bus_addr[0]?odd_q:even_q;
   else if(uart_selected)bus_data_in<=uart_read;
   else case(bus_addr)
    16'hf820:bus_data_in<={panel_lrd,parity_error,cpu_running,panel_start,panel_boot};
    16'hf821:bus_data_in<={panel_lock,panel_init_l,3'b111,rd_control[2:0]};
    default:bus_data_in<=machine_read;
   endcase
  end
  if(bus_wr && bus_addr==16'hf81e)rd_control<=bus_data_out;
  if(local_receive)terminal_rx_toggle<=~terminal_rx_toggle;
  if(tx_valid[1] && terminal_tx_ready)begin terminal_tx_data<=tx_data[15:8];terminal_tx_toggle<=~terminal_tx_toggle;end
  if(io_rd || io_wr || (stack_wr && (stack_wr_addr<16'h8000 || stack_wr_addr>=16'hb7ff)))fault<=1;
 end
end
endmodule
