`timescale 1ns/1ps
// DC610 pp.92–93: IV/DV enable, input PSL V, sticky trap and ATCR clear.
module ccc_arithmetic_trap_tb;
    reg clk=1,init_l=1;
    reg [3:0] control=9;
    reg [7:0] opcode=8'hc0,wb=0;
    wire [7:0] out;
    wire trap_l;
    dc610_ccc dut(.proc_init_l(init_l),.b_clk_l(clk),.d_clk_en_h(1'b1),
        .cc_ctrl_h(control),.d_size_h(2'd2),.wmuxz_h(4'b0),.ir_h(opcode),
        .fpa_z_l(1'b1),.fpa_v_l(1'b1),.fpa_present_l(1'b1),
        .wbus_31_h(1'b0),.wbus_15_h(1'b0),.wbus_h(wb),.wbus_out_h(out),
        .aluv_31_h(1'b0),.aluv_15_h(1'b0),.aluv_7_h(1'b0),
        .aluc_31_l(1'b1),.aluc_15_l(1'b1),.aluc_7_l(1'b1),.arith_trap_l(trap_l));
    task tick; begin #2;clk=0;#2;clk=1;#2;end endtask
    task wr_psl(input [7:0] value);begin control=9;wb=value;tick;end endtask
    initial begin
        #1;init_l=0;#1;init_l=1;#1;
        wr_psl(0);control=15;tick;
        if(trap_l!==1) $fatal(1,"IV disabled generated trap");
        wr_psl(8'h20);control=15;tick;
        if(trap_l!==0) $fatal(1,"Enabled IV failed to request trap");
        control=0;tick;
        if(trap_l!==0) $fatal(1,"Arithmetic request was not sticky");
        control=2;#1;
        if(out[3:0]!==1) $fatal(1,"Wrong integer arithmetic trap code");
        tick;
        if(trap_l!==1) $fatal(1,"ATCR read did not clear request");
        wr_psl(8'h80);opcode=8'h20;control=15;tick;
        if(trap_l!==0) $fatal(1,"Enabled DV failed to request trap");
        opcode=8'hc0;tick;
        if(trap_l!==0) $fatal(1,"Masked IV lost the outstanding decimal trap");
        control=2;#1;
        if(out[3:0]!==6) $fatal(1,"Wrong decimal arithmetic trap code");
        control=0;init_l=0;#2;
        if(trap_l!==1) $fatal(1,"Processor initialization did not clear request");
        $display("PASS: CCC integer and decimal arithmetic trap, ATCR and reset");$finish;
    end
endmodule
