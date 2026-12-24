`timescale 1ns/1ps
module ccc_ir_buffer_tb;
    reg mclk=0,bclk=1;
    reg [7:0] ir=8'hd0;
    wire [7:0] registered_ir,out;
    reg [3:0] ctl=10;
    ka750_ccc_ir_buffer E13(.m_clk_l(mclk),.ir_h(ir),.q_h(registered_ir));
    dc610_ccc ccc(.proc_init_l(1'b1),.b_clk_l(bclk),.d_clk_en_h(1'b1),.cc_ctrl_h(ctl),.d_size_h(2'd2),
        .wmuxz_h(4'b0),.ir_h(registered_ir),.fpa_z_l(1'b1),.fpa_v_l(1'b1),.fpa_present_l(1'b1),
        .wbus_31_h(1'b1),.wbus_15_h(1'b0),.wbus_h(8'b0),.wbus_out_h(out),
        .aluv_31_h(1'b1),.aluv_15_h(1'b0),.aluv_7_h(1'b0),
        .aluc_31_l(1'b1),.aluc_15_l(1'b1),.aluc_7_l(1'b1));
    initial begin
        #2;mclk=1;#2;bclk=0;#2;bclk=1;#2;
        // IRD1 starts decoding HALT on DPM18 while the old MOVL still
        // finishes its CCOP2. E13 holds MOVL through this overlap.
        ctl=14;ir=0;#2;
        if(registered_ir!==8'hd0)$fatal(1,"E13 missing: next opcode reached CCC early");
        bclk=0;#2;bclk=1;#2;ctl=3;#2;
        if(out[3:0]!==8)$fatal(1,"MOVL flags lost during next-opcode decode");
        mclk=0;#2;mclk=1;#2;
        if(registered_ir!==0)$fatal(1,"E13 did not capture next opcode");
        $display("PASS: DPM10 E13 holds CCC opcode across IRD1 overlap");$finish;
    end
endmodule
