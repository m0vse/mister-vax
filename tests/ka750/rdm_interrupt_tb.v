`timescale 1ns/1ps
module rdm_interrupt_tb;
reg clk=0,reset_n=0;always #5 clk=~clk;
wire [15:0] bus_addr,stack_wr_addr,cpu_pc,cpu_sp;
wire [7:0] bus_data_out,stack_wr_data_lo,stack_wr_data_hi,io_port,io_data_out;
reg [7:0] bus_data_in=0;reg bus_ready=0;
wire bus_rd,bus_wr,stack_wr,io_rd,io_wr;
wire [7:0] cpu_a,cpu_b,cpu_c,cpu_d,cpu_e,cpu_h,cpu_l;
wire cpu_halted,cpu_inte,cpu_flag_z,cpu_flag_c,cpu_mask_55,cpu_mask_65,cpu_mask_75,cpu_rst75_pending,cpu_sod;
reg intr=0,trap=0,r75=0,r65=0,r55=0;reg[15:0]vector=16'h0040;
wire ack,ack_trap;reg [7:0] mem[0:65535];integer i,k,acks=0,cycles=0;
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
        .int_req(intr), .int_vector(vector), .int_is_trap(trap), .int_ack(ack),.int_ack_trap(ack_trap),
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
 if(ack)begin
  acks<=acks+1;
  if(ack_trap!==trap)$fatal(1,"Wrong TRAP acknowledge classification");
 end
 if(ack_trap && !ack)$fatal(1,"TRAP acknowledge without interrupt acknowledge");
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
initial begin
 setup;intr=1;start;halt;
 if(acks!=1 || cpu_a!==8'h99 || cpu_b!==1 || cpu_sp!==16'h9001 || mem['h8fff]!==8'h08 || mem['h9000]!==0)$fatal(1,"INTR/EI/odd stack failed");
 setup;mem[6]='hf3;intr=1;start;halt;
 if(acks!=0 || cpu_inte!==0)$fatal(1,"DI accepted INTR");
 // Nonmaskable TRAP wakes a DI halt, returns past HLT, no retrigger while held.
 mem['h24]='h3e;mem['h25]='h66;mem['h26]='hc9;mem[10]='h0c;mem[11]='h76;
 @(negedge clk);trap=1;wait(ack);wait(!cpu_halted);halt;
 if(acks!=1 || cpu_a!==8'h66 || cpu_c!==1 || cpu_sp!==16'h9001)$fatal(1,"TRAP/HLT return failed");
 // 7.5 rising edge is retained while masked; RIM observes it; SIM clears it.
 setup;mem[3]='h3e;mem[4]='h1f;mem[5]='h30;mem[6]='h20;mem[7]='h32;mem[8]=0;mem[9]='h80;mem[10]='h76;
 start;@(negedge clk);r75=1;repeat(2)@(negedge clk);r75=0;halt;
 if(mem['h8000]!==8'h07 || cpu_rst75_pending!==0)$fatal(1,"SIM reset/RIM masks failed %h",mem['h8000]);
 // Pending 7.5 survives masked RIM and has priority over 6.5 and 5.5.
 setup;mem[3]='h20;mem[4]='h32;mem[5]=0;mem[6]='h80;mem[7]='h3e;mem[8]='h08;mem[9]='h30;mem[10]='hfb;mem[11]=0;mem[12]='h76;
 mem['h3c]='h3e;mem['h3d]='h75;mem['h3e]='hc9;
 r55=1;r65=1;start;@(negedge clk);r75=1;repeat(2)@(negedge clk);r75=0;halt;
 if(acks!=1 || cpu_a!==8'h75 || mem['h8000]!==8'h77 || cpu_rst75_pending!==0)$fatal(1,"75 priority/RIM failed %h A=%h",mem['h8000],cpu_a);
 // Level interrupts wake HALT, push the post-HLT PC and return correctly.
 for(k=0;k<2;k=k+1)begin : levels
 integer kind;kind=k;
 setup;mem[10]='h0c;mem[11]='h76;
 mem['h34]='h3e;mem['h35]='h65;mem['h36]='hc9;
 mem['h2c]='h3e;mem['h2d]='h55;mem['h2e]='hc9;
 start;halt;@(negedge clk);if(kind==0)r65=1;else r55=1;
 wait(ack);wait(!cpu_halted);halt;
 if(acks!=1 || cpu_a!==(kind==0?8'h65:8'h55) || cpu_c!==1 || mem['h8fff]!==8'h0a)$fatal(1,"Level/HALT failed");
 end
 // First RIM after TRAP reports saved INTE, subsequent RIM current INTE.
 setup;mem['h24]='h20;mem['h25]='h57;mem['h26]='h20;mem['h27]='h5f;mem['h28]='hc9;mem[10]='h76;
 start;halt;@(negedge clk);intr=1;trap=1;wait(ack);wait(!cpu_halted);halt;
 if(!cpu_d[3] || cpu_e[3] || cpu_inte)$fatal(1,"TRAP saved RIM enable failed");
 // SIM SOD requires bit 6; bit 7 alone cannot change the latch.
 setup;mem[3]='h3e;mem[4]='hc8;mem[5]='h06;mem[6]=0;mem[7]='h30;mem[8]='h3e;mem[9]=0;mem[10]='h30;mem[11]='h76;
 start;halt;if(!cpu_sod || cpu_mask_55 || cpu_mask_65 || cpu_mask_75)$fatal(1,"SIM accumulator/SOD failed");
 $display("PASS 8085 interrupt priority, EI delay, DI, RIM/SIM, TRAP, HALT and odd stack");$finish;
end
endmodule
