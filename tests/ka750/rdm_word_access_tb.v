`timescale 1ns/1ps
module rdm_word_access_tb;
reg clk=0,reset_n=0;always #5 clk=~clk;
wire [15:0] bus_addr,stack_wr_addr,cpu_pc,cpu_sp;
wire [7:0] bus_data_out,stack_wr_data_lo,stack_wr_data_hi,io_port,io_data_out;
reg [7:0] bus_data_in=0;reg bus_ready=0;
wire bus_rd,bus_wr,stack_wr,io_rd,io_wr;
wire [7:0] cpu_a,cpu_b,cpu_c,cpu_d,cpu_e,cpu_h,cpu_l;
wire cpu_halted,cpu_inte,cpu_flag_z,cpu_flag_c,cpu_mask_55,cpu_mask_65,cpu_mask_75,cpu_rst75_pending,cpu_sod;
reg intr=0,trap=0,r75=0,r65=0,r55=0;reg[15:0]vector=16'h0040;
wire ack;reg [7:0] mem[0:65535];integer i,k,acks=0,cycles=0;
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
        .int_req(intr), .int_vector(vector), .int_is_trap(trap), .int_ack(ack),
        .rst75_level(r75), .sid(1'b0), .rst55_level(r55), .rst65_level(r65),
        .pc(cpu_pc), .sp(cpu_sp),
        .reg_a(cpu_a), .reg_b(cpu_b), .reg_c(cpu_c),
        .reg_d(cpu_d), .reg_e(cpu_e), .reg_h(cpu_h), .reg_l(cpu_l),
        .halted(cpu_halted), .inte(cpu_inte),
        .flag_z(cpu_flag_z), .flag_c(cpu_flag_c),
        .mask_55(cpu_mask_55), .mask_65(cpu_mask_65), .mask_75(cpu_mask_75),
        .rst75_pending(cpu_rst75_pending), .sod(cpu_sod)
    );
always @(posedge clk) if(reset_n)begin
 cycles<=cycles+1;bus_ready<=bus_rd;
 if(bus_rd)bus_data_in<=mem[bus_addr];
 if(bus_wr)mem[bus_addr]<=bus_data_out;
 if(stack_wr)begin mem[stack_wr_addr]<=stack_wr_data_lo;mem[stack_wr_addr+1]<=stack_wr_data_hi;end
 if(ack)acks<=acks+1;
 if(cycles>20000)$fatal(1,"Timeout");
end
task setup;
begin
 reset_n=0;intr=0;trap=0;r75=0;r65=0;r55=0;acks=0;
 repeat(4)@(negedge clk);
 for(i=0;i<65536;i=i+1)mem[i]=0;
 // LXI SP,9001; MVI A,08; SIM; EI; NOP; INR B; HLT.
 mem[0]='h31;mem[1]='h01;mem[2]='h90;mem[3]='h3e;mem[4]='h08;mem[5]='h30;mem[6]='hfb;mem[7]=0;mem[8]='h04;mem[9]='h76;
 mem['h40]='h3e;mem['h41]='h99;mem['h42]='hc9;
end endtask
task start;begin @(negedge clk);reset_n=1;end endtask
task halt;begin wait(cpu_halted);repeat(3)@(negedge clk);end endtask
integer reads=0;
always @(posedge clk)if(reset_n && bus_rd)begin
 if(bus_addr==16'h8103 || bus_addr==16'h8203)$fatal(1,"Two-byte load read a neighboring device register");
 if(bus_addr==16'h8101 || bus_addr==16'h8102 || bus_addr==16'h8201 || bus_addr==16'h8202)reads<=reads+1;
end
initial begin
 setup;
 mem[0]='h21;mem[1]='h34;mem[2]='h12;
 mem[3]='h22;mem[4]='h01;mem[5]='h81;
 mem[6]='h21;mem[7]=0;mem[8]=0;
 mem[9]='h2a;mem[10]='h01;mem[11]='h81;
 mem[12]='h44;mem[13]='h4d;
 mem[14]='h11;mem[15]='h01;mem[16]='h82;
 mem[17]='hed;mem[18]='h76;
 mem['h8201]='h78;mem['h8202]='h56;
 start;halt;
 if({cpu_b,cpu_c}!==16'h1234 || {cpu_h,cpu_l}!==16'h5678 || reads!=4 || mem['h8101]!==8'h34 || mem['h8102]!==8'h12)$fatal(1,"Word load/store byte order or access count failed");
 $display("PASS SHLD/LHLD/LHLX odd byte addresses and exactly two read transactions");$finish;
end
endmodule
