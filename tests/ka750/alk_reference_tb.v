`timescale 1ns/1ps
module alk_reference_tb;
    reg [9:0] op=0;
    reg llit=1,loop=0;
    wire double_l;
    alkctldec decoder(.alpctl_h(op),.long_lit_l(llit),.alu_0xxx_l(1'b1),
        .alu_x0xx_l(1'b1),.alu_01xx_l(1'b1),.alu_shl_op_h(1'b0),.alu_shr_op_h(1'b0),
        .loop_flag_h(loop),.muldiv_fast_l(double_l));
    reg [1:0] size=0;
    reg mul_l=1,div_l=1,shift_l=1,shift_r=1,qin=1;
    wire q0,q7,q15,q31,sout_l,sout_r;
    alkqsio routing(.dsize_h(size),.dq_q_shl_l(shift_l),.dq_q_shr_l(shift_r),
        .alushf_force_sout0_h(1'b0),.alpctl_divdbl_l(1'b1),.alpctl_mul_l(mul_l),
        .alpctl_div_l(div_l),.alpctl_rem_l(1'b1),.q_sin_h(qin),
        .q_sout_shl_h(sout_l),.q_sout_shr_h(sout_r),.q_sio0_in_l(1'b1),
        .q_sio7_in_l(1'b0),.q_sio15_in_l(1'b1),.q_sio31_in_l(1'b0),
        .q_sio0_out_l(q0),.q_sio7_out_l(q7),.q_sio15_out_l(q15),.q_sio31_out_l(q31));
    reg a0_l=1, a31_l=1, a_left=0, a_right=0;
    wire a_sout_left,a_sout_right,a0_out_l,a31_out_l;
    alkasio alu_routing(.alpctl_shl_op_h(a_left),.alpctl_shr_op_h(a_right),
        .alu_sin_h(1'b1),.alu_sout_shl_h(a_sout_left),.alu_sout_shr_h(a_sout_right),
        .alu_sio0_in_l(a0_l),.alu_sio31_in_l(a31_l),
        .alu_sio0_out_l(a0_out_l),.alu_sio31_out_l(a31_out_l));
    integer value,lit,lp,ds,count=0;
    reg expected;
    initial begin
        // DC615 pp.42/49: exact fast opcodes and LLIT/LOOP qualification.
        for(value=0;value<1024;value=value+1)
        for(lit=0;lit<2;lit=lit+1)
        for(lp=0;lp<2;lp=lp+1)begin
            op=value;llit=lit;loop=lp;
            expected=lit && lp && (value==10'h269 || value==10'h279 || value==10'h26c || value==10'h27c);
            #1;if(double_l!==~expected)$fatal(1,"ALK double decode op=%h literal=%b loop=%b",op,llit,loop);
            count=count+1;
        end
        // DC615 p.47: multiply shift-in boundary at bit7/15/31.
        mul_l=0;div_l=1;shift_r=0;qin=0;
        for(ds=0;ds<4;ds=ds+1)begin
            size=ds;#1;
            if({q31,q15,q7}!=={3'b111})$fatal(1,"Q input zero must release all pins");
            qin=1;#1;
            if({q31,q15,q7}!=={(ds>=2 ? 1'b0:1'b1),(ds==1 ? 1'b0:1'b1),(ds==0 ? 1'b0:1'b1)})
                $fatal(1,"ALK multiply boundary DSIZE=%d pins=%b%b%b",ds,q31,q15,q7);
            qin=0;
        end
        // DC615 p.46: receive shift-out from the opposite end of the ALU
        // from the pad driven by the shift-input mux.
        a0_l=0;a31_l=1;a_right=1;#1;
        if({a_sout_left,a_sout_right,a0_out_l,a31_out_l}!==4'b0110)
            $fatal(1,"ALK right-shift ASIO routing");
        a0_l=1;a31_l=0;a_right=0;a_left=1;#1;
        if({a_sout_left,a_sout_right,a0_out_l,a31_out_l}!==4'b1001)
            $fatal(1,"ALK left-shift ASIO routing");
        $display("PASS: ALK double enable %0d codes and byte/word/long Q and ALU routing",count);$finish;
    end
endmodule
