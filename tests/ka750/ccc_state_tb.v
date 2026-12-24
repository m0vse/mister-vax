`timescale 1ns/1ps
// DC610 p.94 and CMT098 Table2: signed/unsigned ALUS and retained state.
module ccc_state_tb;
    reg clk=1,en=1;
    reg [3:0] ctl=7,z=4'b0000;
    reg sign=0,carry=0,overflow=0;
    reg [7:0] opcode=8'hd0,data=0;
    wire [1:0] branch;
    wire [7:0] out;
    dc610_ccc dut(.proc_init_l(1'b1),.b_clk_l(clk),.d_clk_en_h(en),.cc_ctrl_h(ctl),.d_size_h(2'd2),
        .wmuxz_h(z),.ir_h(opcode),.fpa_z_l(1'b1),.fpa_v_l(1'b1),.fpa_present_l(1'b1),
        .wbus_31_h(sign),.wbus_15_h(1'b0),.wbus_h(data),.wbus_out_h(out),
        .aluv_31_h(overflow),.aluv_15_h(1'b0),.aluv_7_h(1'b0),
        .aluc_31_l(carry),.aluc_15_l(1'b0),.aluc_7_l(1'b0),.ccbr_h(branch));
    integer i,j;
    reg [1:0] saved;
    task tick;begin #2;clk=0;#2;clk=1;#2;end endtask
    initial begin
        for(i=0;i<16;i=i+1) begin
            {sign,overflow,carry,z[0]}=i[3:0];z[3:1]={3{z[0]}};
            ctl=7;tick;saved={carry,&z};
            if(branch!==saved)$fatal(1,"Unsigned ALUS");
            ctl=0;tick;ctl=4;#2;if(branch!==saved)$fatal(1,"ALUS destroyed by idle cycle");
            en=0;ctl=7;carry=~carry;tick;ctl=4;#2;
            if(branch!==saved)$fatal(1,"ALUS changed with D clock disabled");en=1;
            ctl=6;tick;saved={sign^overflow,&z};
            if(branch!==saved)$fatal(1,"Signed ALUS");
            ctl=8;sign=~sign;#2;
            if(branch!=={saved[1],sign^overflow})$fatal(1,"Compare signs with saved ALUS");
            ctl=0;tick;ctl=9;#2;if(branch!==saved)$fatal(1,"CTRL9 ALUS routing");
        end
        ctl=5;data=0;z=15;tick;
        if(branch!==2'b01)$fatal(1,"Decimal ALUS zero");
        data=8'h13;z=0;tick;
        if(branch!==2'b10)$fatal(1,"Decimal ALUS sign");
        data=8'h25;tick;
        if(branch!==2'b10)$fatal(1,"Decimal ALUS sign 5");
        data=8'h80;tick;
        if(branch!==2'b00)$fatal(1,"Decimal sign must use the low digit");
        // Initialize C through the actual CC write path, then execute both
        // instruction-specific operations and read the stored flags.
        ctl=10;data=1;tick;sign=0;z=0;overflow=1;opcode=8'hd0;ctl=14;tick;
        ctl=3;#2;if(out[3:0]!==1)$fatal(1,"MOVL must clear V and retain C");
        sign=1;ctl=14;tick;ctl=3;#2;
        if(out[3:0]!==9)$fatal(1,"MOVL negative flag");
        opcode=8'hd6;sign=1;overflow=1;z=0;carry=0;ctl=12;tick;ctl=3;#2;
        if(out[3:0]!==11)$fatal(1,"INCL overflow/negative flags and carry");
        sign=0;overflow=0;z=15;carry=0;ctl=12;tick;ctl=3;#2;
        if(out[3:0]!==5)$fatal(1,"INCL zero flag");
        $display("PASS: signed/unsigned ALUS, idle retention and D clock gating");$finish;
    end
endmodule
