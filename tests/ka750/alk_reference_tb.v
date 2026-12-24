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
    reg [3:0] alu_op=0;
    wire add_order,sub_order;
    alkaludec arithmetic_decode(.alu_h(alu_op),.long_lit_l(llit),
        .alu_01xx_h(add_order),.sub_op_h(sub_order));
    reg [9:0] shift_order=0;
    reg shift_llit_l=1,shift_qd=0;
    wire q_shift_in_l;
    wire [6:4] literal_opcode_high;
    wire [1:0] literal_opcode_low,literal_wbus;
    wire [4:0] literal_shift_pins;
    wire literal_carry_l,literal_bcd_l,literal_double_h;
    dc615_alk shift_control(.qdck_l(shift_qd),.alpctl_h(shift_order),.rot_h(6'h2b),
        .dsize_h(2'b10),.spw_h(2'b00),.pslc_h(1'b0),.llit_l(shift_llit_l),.c31_l(1'b1),
        .a_so31_l(1'b0),.a_so0_l(1'b0),.q_so31_l(1'b1),.q_so15_l(1'b1),
        .q_so7_l(1'b1),.q_so0_l(1'b1),.wbus_h(2'b00),.q_si31_l(q_shift_in_l),
        .a_si0_l(literal_shift_pins[0]),.a_si31_l(literal_shift_pins[1]),
        .q_si0_l(literal_shift_pins[2]),.q_si7_l(literal_shift_pins[3]),.q_si15_l(literal_shift_pins[4]),
        .alk_op_64_h(literal_opcode_high),.alk_op_10_h(literal_opcode_low),
        .wbus_h_out(literal_wbus),.cout_l(literal_carry_l),.bcd_l(literal_bcd_l),.dbl_h(literal_double_h));
    reg qd=0, divider_inactive=1;
    wire div_loop;
    wire [6:4] div_opcode;
    alkmdsm divide_setup(.qdclk_l(qd),.alu_0xxx_l(1'b1),.alu_x0xx_l(1'b1),
        .alpctl_wb_loopf_h(1'b0),.alpctl_mul_l(1'b1),.alpctl_div_l(divider_inactive),
        .alpctl_rem_l(1'b1),.alpctl_divdbl_l(1'b1),.alpctl_wx_srot_l(1'b1),
        .alpctl_sub_or_logic_l(1'b1),.c32_in_h(1'b1),.q_sout_shr_h(1'b0),
        .alpctl_h(7'h7e),.alkop_64_h(div_opcode),.loop_flag_h(div_loop));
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
        // DC615 pp.42–43: the ADD and SUB mnemonics are disjoint.
        for(lit=0;lit<2;lit=lit+1)
        for(value=0;value<16;value=value+1)begin
            llit=lit;alu_op=value;#1;
            if(add_order !== (lit!=0 && value>=4 && value<8) ||
               sub_order !== (lit!=0 && (value<4 || value==12)))
                $fatal(1,"ALK ADD/SUB decoding ALU=%h LLIT=%b",alu_op,llit);
        end
        // DC615 chart 4: both ALU shift-out pins carry one here. Q SR
        // receives zero during ALU SL, then ASIO 00 during ALU SR.
        shift_order=10'h06f;#1;
        if(q_shift_in_l!==1'b1)$fatal(1,"ALK Q SR during ALU SL must insert zero");
        shift_order=10'h06b;#1;
        if(q_shift_in_l!==1'b0)$fatal(1,"ALK Q SR during ALU SR must insert ASIO 00");
        // DC615 LLIT L overrides all ALPCTL encodings. ECKAC 03C even
        // puts 27F and 2FF on the nominal ALPCTL lines as literal data.
        shift_llit_l=0;
        for(value=0;value<1024;value=value+1)begin
            shift_order=value;#1;
            if({literal_opcode_high,literal_opcode_low}!==5'b01100 ||
               {q_shift_in_l,literal_shift_pins}!==6'b111111 ||
               literal_wbus!==2'b11 || literal_carry_l!==1'b0 ||
               literal_bcd_l!==1'b1 || literal_double_h!==1'b0)
                $fatal(1,"ALK changed an ALP control output during LLIT, ALPCTL=%h",shift_order);
        end
        shift_llit_l=1;shift_order=10'h00f;
        #1;shift_qd=1;#1;shift_qd=0;
        if({shift_control.alkc_flag_h,shift_control.aluso_flag_h}!==2'b11)
            $fatal(1,"ALK literal flag test could not prime ALKC/ALUSO");
        shift_llit_l=0;shift_order=10'h279;
        #1;shift_qd=1;#1;shift_qd=0;
        if({shift_control.alkc_flag_h,shift_control.aluso_flag_h,shift_control.loop_flag_h}!==3'b110)
            $fatal(1,"ALK decoded a literal as MUL and modified its flags");
        shift_llit_l=1;
        #1;shift_qd=1;#1;shift_qd=0;
        if(shift_control.loop_flag_h!==1'b1)$fatal(1,"MUL did not set LOOP");
        shift_llit_l=0;shift_order=10'h378;
        #1;shift_qd=1;#1;shift_qd=0;
        if(shift_control.loop_flag_h!==1'b0)$fatal(1,"Literal readback alias did not clear LOOP");
        // DC615 p.44 and chart 7: DIV- captures TOG during setup; a
        // low ALUC31 L selects opcode bit 4 in the ensuing LOOP cycle.
        divider_inactive=0;#1;qd=1;#1;
        if(div_loop!==1'b1 || div_opcode[4]!==1'b1)
            $fatal(1,"ALK DIV- setup carry was lost during the first loop transition");
        $display("PASS: ALK double enable %0d codes and byte/word/long Q and ALU routing",count);$finish;
    end
endmodule
