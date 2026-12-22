`timescale 1ns/1ps
`include "srkmacros.vh"
module srm_reference_tb;
    reg [7:0] m=0,r=0;
    reg [1:0] id=0,pri=0;
    reg [5:0] sec=0;
    reg [2:0] sh=0;
    wire [8:0] out;
    dc613_srm dut(.phase_h(1'b0),.rbus_l(~r),.mbus_l(~m),.mbxx_l(1'b1),
        .litrl_h(3'b0),.cid_l(~id),.mb31_l(1'b1),.shf_l(~sh),
        .pri_l(~pri),.sec_l(~sec),.sbus_h(9'h1ff),.sbus_out_h(out));
    integer chip,value,shift,operation,count=0;
    reg [8:0] expected;
    reg [15:0] rr;
    initial begin
        for(chip=0;chip<4;chip=chip+1)
            for(value=0;value<256;value=value+1) begin
                id=chip;m=value;r=value^8'h69;pri=`PRI_SECOND;sh=0;
                // Independent SRM Table 3 pin lists, pp.335/337.
                for(operation=0;operation<4;operation=operation+1) begin
                    case(operation)
                        0: begin sec=`SEC_FPFRACT;expected={1'b0,(m[1]|(id==3)),m[0],m[7:4],r[7:6]};end
                        1: begin sec=`SEC_BCDSWAP;expected={1'b0,(m[1]|(id==3)),m[0],m[3:2],m[5:4],m[7:6]};end
                        2: begin sec=`SEC_CVTPN;expected={1'b0,r[4],m[2],r[0],m[3],r[1],m[0],r[0],m[1]};end
                        3: begin sec=`SEC_CVTNP;expected={1'b0,r[4],r[6],r[0],r[2],m[4],m[6],m[0],m[2]};end
                    endcase
                    #2;
                    if(out!==expected) $fatal(1,"SRM Table 3 mismatch function=%h ID=%d M=%h R=%h got=%h expected=%h",sec,id,m,r,out,expected);
                    count=count+1;
                end
                pri=`PRI_EXTZ_RR;sec=6'h3f;rr={r,r};
                for(shift=0;shift<8;shift=shift+1) begin
                    sh=shift;expected=rr>>shift;#2;
                    if(out!==expected) $fatal(1,"SRM RR source mismatch");
                    count=count+1;
                end
            end
        $display("PASS: SRM reference %0d cases",count);$finish;
    end
endmodule
