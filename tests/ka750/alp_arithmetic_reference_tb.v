`timescale 1ns/1ps
module alp_arithmetic_reference_tb;
    reg [3:0] a=0,b=0;
    reg [9:0] op=0;
    reg ci=0,low_in=0,high_in=0;
    wire [3:0] result;
    wire p_l,g_l;
    dc608_alp dut(.qdck_l(1'b0),.lck_l(1'b0),.wbus_h_out(result),
        .rbus_l(~b),.mbus_l(~a),.sbus_h(7'b0),.opc_h(op),.shf_l(2'b11),
        .cyin_l(~ci),.ext_l(1'b1),.mbxe_l(1'b1),
        .a_si0_l(~low_in),.a_si3_l(~high_in),.q_si0_l(1'b1),.q_si3_l(1'b1),
        .p_l(p_l),.g_l(g_l));
    integer aa,bb,c,alu,serial,count=0,total;
    reg [3:0] expected,raw;
    reg expected_p,expected_g,check_flags;
    reg [127:0] p_row[0:15],g_row[0:15];
    initial begin
        // Independent H/L transcription of DC608 Tables3/4, printed68/69.
        // Columns run B=0..15; H releases the active-low pad.
        p_row[0]="HHHHHHHHHLHLHLHL";g_row[0]="HHHHHHHHHHLLLLLL";
        p_row[1]="HHHHHHHHLHLHLHLH";g_row[1]="HHHHHHHHHLLLLLLL";
        p_row[2]="HHHHHHHLHLHLHLHL";g_row[2]="HHHHHHHHLLLLLLLL";
        p_row[3]="HHHHHHLHLHLHLHLH";g_row[3]="HHHHHHHLLLLLLLLL";
        p_row[4]="HHHHHLHLHLHLHLHL";g_row[4]="HHHHHHLLLLLLHHLL";
        p_row[5]="HHHHLHLHLHLHLHLH";g_row[5]="HHHHHLLLLLLLHLLL";
        p_row[6]="HHHLHLHLHLHLHLHL";g_row[6]="HHHHLLLLLLLLLLLL";
        p_row[7]="HHLHLHLHLHLHLHLH";g_row[7]="HHHLLLLLLLLLLLLL";
        p_row[8]="HLHLHLHLHLHLHLHL";g_row[8]="HHLLLLLLLLLLLLLL";
        p_row[9]="LHLHLHLHLHLHLHLH";g_row[9]="HLLLLLLLLLLLLLLL";
        p_row[10]="HLHLHLHLHLHLHLHL";g_row[10]="LLLLLLLLLLLLLLLL";
        p_row[11]="LHLHLHLHLHLHLHLH";g_row[11]="LLLLLLLLLLLLLLLL";
        p_row[12]="HLHLHLHLHLHLHLHL";g_row[12]="LLLLHHLLLLLLLLLL";
        p_row[13]="LHLHLHLHLHLHLHLH";g_row[13]="LLLLHLLLLLLLLLLL";
        p_row[14]="HLHLHLHLHLHLHLHL";g_row[14]="LLLLLLLLLLLLLLLL";
        p_row[15]="LHLHLHLHLHLHLHLH";g_row[15]="LLLLLLLLLLLLLLLL";
        // DC608 p.62-63 arithmetic and shift definitions. Distinct serial
        // inputs detect a high-pin/low-pin alias even when nibble data agree.
        for(alu=0;alu<16;alu=alu+1)
        for(aa=0;aa<16;aa=aa+1)
        for(bb=0;bb<16;bb=bb+1)
        for(c=0;c<2;c=c+1)
        for(serial=0;serial<4;serial=serial+1) begin
            a=aa;b=bb;ci=c;op=alu*4;low_in=serial&1;high_in=(serial>>1)&1;
            check_flags=1;
            case(alu)
                0,1,2,3: begin total=aa-bb+c-1;raw=total;expected_p=aa==bb;expected_g=aa>bb;end
                4,5,6,7: begin total=aa+bb+c;raw=total;expected_p=aa+bb==15;expected_g=aa+bb>15;end
                8,10,11: begin raw=a&b;check_flags=0;end
                9: begin raw=a|b;check_flags=0;end
                12: begin total=bb-aa+c-1;raw=total;expected_p=aa==bb;expected_g=bb>aa;end
                13: begin raw=a^b;check_flags=0;end
                14: begin raw=a&~b;check_flags=0;end
                15: begin raw=~a&b;check_flags=0;end
            endcase
            expected=raw;
            case(alu)
                2,6,10: expected={high_in,raw[3:1]};
                3,7,11: expected={raw[2:0],low_in};
                1: if(total<0)expected=raw+10;
                5: begin
                    // Decimal arithmetic is defined here for valid digits;
                    // additional non-decimal inputs are checked below.
                    if(aa>9 || bb>9) check_flags=0;
                    else begin
                        expected=total>=10 ? total-10 : total;
                        expected_p=(aa+bb>=9) && ((aa+bb)%2==1);expected_g=aa+bb>9;
                    end
                end
            endcase
            #2;
            if(!((alu==1 || alu==5) && (aa>9 || bb>9)) && result!==expected)
                $fatal(1,"ALP arithmetic alu=%h A=%h B=%h ci=%b shift=%b%b got=%h expected=%h",alu,a,b,ci,high_in,low_in,result,expected);
            if(check_flags && {p_l,g_l}!=={~expected_p,~expected_g})
                $fatal(1,"ALP carry flags alu=%h A=%h B=%h got=%b%b expected=%b%b",alu,a,b,p_l,g_l,~expected_p,~expected_g);
            count=count+1;
        end
        op=10'h014;ci=0;
        for(aa=0;aa<16;aa=aa+1)for(bb=0;bb<16;bb=bb+1)begin
            a=aa;b=bb;#2;
            if(p_l!==(p_row[aa][(15-bb)*8+:8]=="H") ||
               g_l!==(g_row[aa][(15-bb)*8+:8]=="H"))
                $fatal(1,"Quasi-BCD reference grid A=%h B=%h P/G=%b%b",a,b,p_l,g_l);
        end
        // DC608 Table 4 explicitly defines unusual quasi-BCD cases. Do not
        // replace the table with a decimal A+B>9 approximation for invalid BCD.
        op=10'h014;ci=0;a=12;b=4;#2;
        if(g_l!==1) $fatal(1,"BCD Table4 A=12 B=4 must release G");
        a=12;b=6;#2;if(g_l!==0)$fatal(1,"BCD Table4 A=12 B=6 must assert G");
        a=8;b=8;#2;if(g_l!==0)$fatal(1,"BCD Table4 A=8 B=8 must assert G");
        $display("PASS: ALP arithmetic/flags/serial pins %0d cases",count);$finish;
    end
endmodule
