`timescale 1ns/1ps
// Original RDM ROM execution up to 00A2, before peripheral initialization.
// Behavioral ROM/RAM; no DPM or UART model and no CPU state injection.
module rdm_startup_tb;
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
integer i, cycles=0, fault=0, maintenance_writes=0;
reg checksum_done=0, pattern_low=0, pattern_high=0;
reg [7:0] expected_status;
reg [4095:0] rom_path;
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
        .int_req(1'b0), .int_vector(16'h0000), .int_is_trap(1'b0), .int_ack(),
        .rst75_level(1'b0), .sid(1'b0), .rst55_level(1'b0), .rst65_level(1'b0),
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
 if($value$plusargs("FAULT=%d",fault)) begin end
 if(fault<0 || fault>2)$fatal(1,"Invalid fault case");
 $readmemh(rom_path,mem,0,8191);
 if(fault==1)mem[16'h1fff]=mem[16'h1fff]^8'h01;
 expected_status = fault==1 ? 8'hfe : fault==2 ? 8'hff : 8'h00;
 for(i=32768;i<47104;i=i+1)mem[i]=8'ha5;
 repeat(5) @(negedge clk);reset_n=1;
end
always @(posedge clk)if(reset_n)begin
 cycles<=cycles+1;

 bus_ready<=bus_rd;
 if(bus_rd) begin
  if(bus_addr>=16'h2000 && !(bus_addr>=16'h8000 && bus_addr<16'hb800)) $fatal(1,"Unmapped read %h pc=%h",bus_addr,cpu_pc);
  if((^bus_addr)===1'bx)$fatal(1,"Unknown read address");
  bus_data_in<=mem[bus_addr] ^ ((fault==2 && bus_addr==16'h9400) ? 8'h01 : 8'h00);
 end
 if(bus_wr)begin
  if(bus_addr>=16'h8000 && bus_addr<16'hb800)mem[bus_addr]<=bus_data_out;
  else if(bus_addr==16'hf81e || bus_addr==16'hf81d)maintenance_writes<=maintenance_writes+1;
  else $fatal(1,"Unmapped write %h pc=%h",bus_addr,cpu_pc);
 end
 if(stack_wr)begin
  if(stack_wr_addr<16'h8000 || stack_wr_addr>=16'hb7ff)$fatal(1,"Bad stack %h",stack_wr_addr);
  mem[stack_wr_addr]<=stack_wr_data_lo;mem[stack_wr_addr+1]<=stack_wr_data_hi;
 end
 if(io_rd || io_wr)$fatal(1,"Unexpected port I/O before milestone");
 if(cpu_pc==16'h0076)checksum_done<=1;
 if(cpu_pc==16'h0080)pattern_low<=1;
 if(cpu_pc==16'h008a)pattern_high<=1;
 if(cpu_pc==16'h00a2)begin
  if(mem[16'h8000]!==expected_status)$fatal(1,"Wrong startup status %h, expected %h",mem[16'h8000],expected_status);
  if(fault==0 && (!checksum_done || !pattern_low || !pattern_high))$fatal(1,"Missing startup phases");
  if(fault==1 && checksum_done)$fatal(1,"Bad ROM escaped checksum");
  if(fault==2 && checksum_done)$fatal(1,"Bad RAM escaped initial test");
  if(maintenance_writes!=2)$fatal(1,"Unexpected maintenance setup writes");
  $display("RDM_STARTUP {\"fault\":%0d,\"status_byte\":\"%02h\",\"cycles\":%0d,\"checksum_completed\":%0d,\"pattern_low\":%0d,\"pattern_high\":%0d}",fault,mem[16'h8000],cycles,checksum_done,pattern_low,pattern_high);
  $finish;
 end
 if(cycles>50000000)$fatal(1,"Timeout PC=%h status=%h",cpu_pc,mem[16'h8000]);
end
endmodule
