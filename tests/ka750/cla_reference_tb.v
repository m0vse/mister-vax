`timescale 1ns/1ps
module cla_reference_tb;
    reg [7:0] p=0,g=0;
    reg ci=0,binary_mode=0;
    wire [7:0] co;
    wire bin8,bcd8,any_carry;
    dc612_cla dut(.bcd_l(binary_mode),.ci_l(~ci),.p_l(~p),.g_a_l(~g),.g_b_l(~g),
        .co_l(co),.bin8_l(bin8),.bcd8_l(bcd8),.c_h(any_carry),
        .sb_h(1'b0),.muxa_h(1'b0),.muxb_h(1'b0),.muxs_h(1'b0));
    integer pp,gg,cc,mode,i,k,count=0;
    reg carry;
    reg [7:0] expected;
    integer order[0:7];
    initial begin
        // DC612 Table2 p.112: named BCD chain, LSB to MSB.
        order[0]=6;order[1]=7;order[2]=4;order[3]=5;
        order[4]=2;order[5]=3;order[6]=0;order[7]=1;
        for(mode=0;mode<2;mode=mode+1)
        for(pp=0;pp<256;pp=pp+1)
        for(gg=0;gg<256;gg=gg+1)
        for(cc=0;cc<2;cc=cc+1)begin
            p=pp;g=gg;ci=cc;binary_mode=mode;carry=cc;
            for(i=0;i<8;i=i+1)begin
                k=mode ? i : order[i];
                expected[k]=~carry;carry=g[k] | (p[k] & carry);
            end
            #1;
            if(co!==expected || (bin8 & bcd8)!== (~carry) ||
               bin8!==(mode ? ~carry : 1'b1) || bcd8!==(mode ? 1'b1 : ~carry) ||
               any_carry!==((|(~expected))|carry))
                $fatal(1,"CLA Table2 mode=%b P=%h G=%h ci=%b got=%h want=%h",binary_mode,p,g,ci,co,expected);
            count=count+1;
        end
        $display("PASS: CLA binary/BCD carry chains %0d cases",count);$finish;
    end
endmodule
