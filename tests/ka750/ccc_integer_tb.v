`timescale 1ns/1ps
// Independent DC610 pp.95–98 vectors through the actual stored CC interface.
module ccc_integer_tb;
    reg clk=1;
    reg [3:0] ctl=10,z=0;
    reg [1:0] size=2;
    reg sign=0,carry_l=0,overflow=0;
    reg [7:0] opcode=0,data=0;
    wire [7:0] out;
    reg split_sign=0,word_sign=0;
    wire sign7=split_sign ? data[7] : sign;
    wire sign15=split_sign ? word_sign : sign;
    dc610_ccc dut(.proc_init_l(1'b1),.b_clk_l(clk),.d_clk_en_h(1'b1),.cc_ctrl_h(ctl),.d_size_h(size),
        .wmuxz_h(z),.ir_h(opcode),.fpa_z_l(1'b1),.fpa_v_l(1'b1),.fpa_present_l(1'b1),
        .wbus_31_h(sign),.wbus_15_h(sign15),.wbus_h({sign7,data[6:0]}),.wbus_out_h(out),
        .aluv_31_h(overflow),.aluv_15_h(overflow),.aluv_7_h(overflow),
        .aluc_31_l(carry_l),.aluc_15_l(carry_l),.aluc_7_l(carry_l));
    task tick;begin #2;clk=0;#2;clk=1;#2;end endtask
    integer group,variant,n,sz,op;
    reg take;
    reg [3:0] expected;
    reg old_c,negative,zero,ov,borrow;
    initial begin
        for(sz=0;sz<4;sz=sz+1) for(group=0;group<9;group=group+1)
        for(variant=0;variant<3;variant=variant+1) for(n=0;n<32;n=n+1) begin
            size=sz;{negative,zero,ov,borrow,old_c}=n[4:0];
            // Seed old C with opposite/new-result combinations, so retention
            // cannot accidentally pass for an instruction that updates C.
            sign=0;data={7'b0,old_c};ctl=10;tick;
            sign=negative;z={4{zero}};overflow=ov;carry_l=borrow;
            op=variant*32;
            case(group)
                0:begin opcode=8'h80+op;ctl=12;expected={negative,zero,ov,!borrow};end // ADD
                1:begin opcode=8'h82+op;ctl=14;expected={negative,zero,ov,borrow};end // SUB
                2:begin opcode=8'h91+op;ctl=12;expected={negative^ov,zero,1'b0,borrow};end // CMP
                3:begin opcode=8'h95+op;ctl=12;expected={negative,zero,2'b00};end // TST
                4:begin opcode=8'h96+op;ctl=12;expected={negative,zero,ov,!borrow};end // INC
                5:begin opcode=8'h97+op;ctl=12;expected={negative,zero,ov,borrow};end // DEC
                6:begin opcode=8'h8e+op;ctl=12;expected={negative,zero,ov,borrow};end // NEG
                7:begin opcode=8'h88+op;ctl=14;expected={negative,zero,1'b0,old_c};end // BIS
                8:begin opcode=8'h90+op;ctl=14;expected={negative,zero,1'b0,old_c};end // MOV
            endcase
            tick;ctl=3;#2;
            if(out[3:0]!==expected)
                $fatal(1,"CC opcode=%h size=%d vector=%d got=%b expected=%b",opcode,size,n,out[3:0],expected);
        end
        // DC610 pp.93–94 native branch truth table, all16 NZVC states.
        for(n=0;n<16;n=n+1) for(op=18;op<32;op=op+1) if(op!=22 && op!=23) begin
            sign=0;data=n;ctl=10;tick;opcode=op;ctl=1;#2;
            case(op)
                18:take=!n[2];19:take=n[2];
                20:take=!(n[3]|n[2]);21:take=n[3]|n[2];
                24:take=!n[3];25:take=n[3];
                26:take=!(n[0]|n[2]);27:take=n[0]|n[2];
                28:take=!n[1];29:take=n[1];
                30:take=!n[0];31:take=n[0];
            endcase
            if(dut.ccbr_h!=={1'b0,take})$fatal(1,"Native branch opcode=%h NZVC=%h",opcode,n);
        end
        opcode=8'hff;ctl=12;tick;ctl=3;#2;
        if(!$isunknown(out[3:0]))$fatal(1,"Unsupported operation silently invented flags");
        // ECKAB 091 lines 559 and 569. MOV CCOP1 samples the size-selected
        // sign even when signed addition overflows.
        for(sz=0;sz<3;sz=sz+1) for(n=0;n<4;n=n+1) begin
            size=sz;opcode=8'h90+(sz<<5);ctl=12;
            sign=n[1];overflow=n[0];tick;
            if(dut.cc_h[3]!==sign)$fatal(1,"MOV CCOP1 sign IR=%h",opcode);
        end
        // ECKAB 08F, vectors 02/04/08/15/17/1B: CCOP2 examines the low
        // word and the active-low carry input independently of SIZE.
        opcode=8'h41;ctl=14;size=0;z=4'b1110;carry_l=1;tick;
        if(dut.cc_h[3]!==0)$fatal(1,"CCOP2 nonzero low byte");
        size=1;z=4'hf;tick;
        if(dut.cc_h[3]!==1)$fatal(1,"CCOP2 zero word");
        z=4'b1100;sign=1;tick;
        if(dut.cc_h[3]!==0)$fatal(1,"CCOP2 negative nonzero word");
        z=4'b1011;carry_l=0;tick;
        if(dut.cc_h[3]!==0)$fatal(1,"CCOP2 carry out");
        size=2;z=4'b0111;carry_l=1;tick;
        if(dut.cc_h[3]!==1)$fatal(1,"CCOP2 upper longword sign");
        size=0;z=4'b1110;tick;
        if(dut.cc_h[3]!==0)$fatal(1,"CCOP2 byte sign");
        // ECKAB 091 iterations 06 and 0B have identical word signs.
        // Only the latter overflows. Iteration 21 selects floating sign.
        opcode=8'hee;size=1;sign=0;overflow=0;ctl=12;tick;
        if(dut.cc_h[3]!==0)$fatal(1,"EXTV word sign");
        overflow=1;tick;
        if(dut.cc_h[3]!==1)$fatal(1,"EXTV word overflow");
        split_sign=1;word_sign=0;data=8'h80;opcode=8'h4f;size=0;tick;
        if(dut.cc_h[3]!==0)$fatal(1,"ACBF selected byte sign");
        split_sign=0;
        // ECKAB 093, vectors 05, 0B and 0D. The same low zero lanes
        // distinguish floating word, integer byte and full result.
        ctl=14;size=1;z=4'b0011;opcode=8'h4e;tick;
        if(dut.cc_h[2]!==1)$fatal(1,"Floating exponent word zero");
        opcode=8'h08;tick;
        if(dut.cc_h[2]!==0)$fatal(1,"String longword zero");
        opcode=8'h96;size=0;z=4'b0001;tick;
        if(dut.cc_h[2]!==1)$fatal(1,"Byte increment zero");
        opcode=8'he8;tick;
        if(dut.cc_h[2]!==1)$fatal(1,"Bit branch byte zero");
        opcode=8'h86;tick;
        if(dut.cc_h[2]!==1)$fatal(1,"Divide byte zero");
        opcode=8'h40;tick;
        if(dut.cc_h[2]!==1)$fatal(1,"Floating add CCOP2 narrow zero");
        opcode=8'h44;tick;
        if(dut.cc_h[2]!==0)$fatal(1,"Floating multiply low word nonzero");
        // ECKAB 095 and 097. Vary unused lanes, ALUV and ALUC L
        // independently. Case inequality catches an undriven select.
        for(n=0;n<16;n=n+1) begin
            ctl=14;size=0;z={3'b111,n[0]};z[3]=n[1];
            overflow=n[2];carry_l=n[3];
            opcode=8'h06;tick;
            if(dut.cc_h[1]!==z[0])$fatal(1,"CCOP2 sized zero to V");
            opcode=8'h44;tick;
            if(dut.cc_h[2:1]!=={z[0],~(&z)})$fatal(1,"CCOP2 floating residue");
            opcode=8'h18;tick;
            if(dut.cc_h[1]!==overflow)$fatal(1,"CCOP2 overflow");
            opcode=8'h46;tick;
            if(dut.cc_h[1]!==0)$fatal(1,"CCOP2 V clear");
            ctl=12;opcode=8'h9e;tick;
            if(dut.cc_h[0]!==carry_l)$fatal(1,"CCOP1 address carry");
            opcode=8'h90;tick;
            if(dut.cc_h[0]!==1)$fatal(1,"CCOP1 MOV carry");
            opcode=8'he0;tick;
            if(dut.cc_h[0]!==0)$fatal(1,"CCOP1 bit branch carry");
        end
        ctl=14;size=0;z=4'b0001;
        force dut.comp_h=1'b1;
        opcode=8'h04;tick;
        if(dut.cc_h[2]!==1)$fatal(1,"ECKAB 094 control byte zero");
        // Keep the byte lanes fixed across the two compare address modes.
        opcode=8'h20;tick;
        if(dut.cc_h[2]!==0)$fatal(1,"ECKAB 094 compare zero vector 5");
        opcode=8'h26;tick;
        if(dut.cc_h[2]!==0)$fatal(1,"ECKAB 094 compare zero vector 7");
        size=2;z=4'hf;opcode=8'h22;tick;
        if(dut.cc_h[2]!==1)$fatal(1,"ECKAB 094 long zero");
        split_sign=1;ctl=12;
        for(n=0;n<4;n=n+1) begin
            opcode=n==0 ? 6 : 0;
            size=(n==1 || n==2) ? 1 : 0;
            word_sign=n==1;data=n==3 ? 8'h80 : 0;
            tick;
            if(dut.cc_h[3]!==n[0])$fatal(1,"ECKAB 092 sign vector %d",n+1);
        end
        split_sign=0;
        for(sz=0;sz<2;sz=sz+1) for(group=0;group<6;group=group+1)
        for(n=0;n<32;n=n+1) begin
            size=sz;{negative,zero,ov,borrow,old_c}=n[4:0];
            sign=0;data={7'b0,old_c};ctl=10;tick;
            sign=negative;z={4{zero}};overflow=ov;carry_l=borrow;
            opcode=sz ? 0 : 8'h80;
            case(group)
                0:begin opcode=opcode|8'h10;ctl=12;expected={negative,zero,1'b0,old_c};end // MOV
                1:begin opcode=opcode|8'h0a;ctl=12;expected={negative,zero,2'b00};end // CLR
                2:begin opcode=opcode|8'h0b;ctl=12;expected={negative,zero,2'b00};end // TST
                3:begin opcode=opcode|8'h20;ctl=14;expected={negative^ov,zero,ov,borrow};end // CMP
                4:begin opcode=opcode|8'h0a;ctl=14;expected={negative,zero,ov,borrow};end // COM
                5:begin opcode=opcode|8'h0b;ctl=14;expected={negative,zero,ov,borrow};end // NEG
            endcase
            tick;ctl=3;#2;
            if(out[3:0]!==expected)$fatal(1,"Compatibility IR=%h got=%h expected=%h",opcode,out,expected);
        end
        // ECKAB 090 vectors 4 and 7 discriminate the overflow term.
        size=0;ctl=14;overflow=1;sign=0;opcode=8'h22;tick;
        if(dut.cc_h[3]!==0)$fatal(1,"Compatibility sign on positive result");
        sign=1;opcode=8'h24;tick;
        if(dut.cc_h[3]!==1)$fatal(1,"Compatibility sign on negative result");
        size=2;opcode=8'h80;tick;
        if(dut.cc_h[3]!==1)$fatal(1,"Compatibility long sign");
        // ECKAB 096, IR 24. The first result sets long overflow and
        // the second has a nonzero high word without long overflow.
        ctl=10;data=0;sign=0;tick;
        ctl=14;size=2;opcode=8'h24;z=4'b1101;overflow=1;tick;
        if(dut.cc_h[1]!==0)$fatal(1,"Compatibility word shift upper zero");
        z=4'b1000;overflow=0;tick;
        if(dut.cc_h[1]!==1)$fatal(1,"Compatibility word shift upper nonzero");
        ctl=10;data=8;tick;
        ctl=14;tick;
        if(dut.cc_h[1]!==0)$fatal(1,"Compatibility rotate with incoming N");
        // ECKAB 098, Table 1. Vary the pin separately so a fixed
        // flag cannot pass on the original additions alone.
        ctl=12;
        for(n=0;n<2;n=n+1)begin
            carry_l=n[0];
            opcode=8'h22;tick;
            if(dut.cc_h[0]!==~carry_l)$fatal(1,"Compare word carry");
            opcode=8'ha6;tick;
            if(dut.cc_h[0]!==carry_l)$fatal(1,"Compare byte borrow");
            opcode=8'ha0;tick;
            if(dut.cc_h[0]!==~carry_l)$fatal(1,"Compare byte carry");
            opcode=8'h20;tick;
            if(dut.cc_h[0]!==carry_l)$fatal(1,"Compare word borrow");
            opcode=8'h04;tick;
            if(dut.cc_h[0]!==carry_l)$fatal(1,"Control negative carry");
            opcode=8'h06;tick;
            if(dut.cc_h[0]!==~carry_l)$fatal(1,"Control positive carry");
        end
        // DC610 Table 6 p.105. ECKAB 098 iteration 09 executes BITB
        // with IR B3 and incoming C clear. Exercise all source fields and
        // both C values with ALUC L independent of saved C.
        ctl=10;sign=0;data=0;tick;
        ctl=12;opcode=8'hb3;size=0;carry_l=0;overflow=1;z=4'b1101;tick;
        if(dut.cc_h[0]!==0)$fatal(1,"ECKAB 098 iteration 09 carry=%b",dut.cc_h[0]);
        for(op=0;op<256;op=op+1)
        if((op & 127)>=48 && (op & 127)<96 || (op & 254)==120)
        for(n=0;n<16;n=n+1)begin
            ctl=10;sign=0;data={7'b0,n[0]};tick;
            ctl=12;opcode=op;size=opcode[7] ? 0 : 1;
            carry_l=n[1];sign=n[2];z={4{n[3]}};overflow=1;tick;
            if(dut.cc_h!=={sign,n[3],1'b0,n[0]})
                $fatal(1,"Compatibility logical IR=%h old C=%b got %b",opcode,n[0],dut.cc_h);
        end
        release dut.comp_h;
        $display("PASS: 3456 DEC CCC integer flag vectors, all data sizes; unknown unsupported operation");$finish;
    end
endmodule
