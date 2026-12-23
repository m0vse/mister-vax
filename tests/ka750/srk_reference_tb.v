`timescale 1ns/1ps
`include "ucodedef.vh"

module srk_reference_tb;
    reg qd=0;
    reg [5:0] rot=0;
    reg [7:0] sbus=0;
    reg [3:0] wmuxz=4'hf;
    wire [4:0] shift_l;
    wire [1:0] primary_l;
    wire [5:0] secondary_l;
    wire [7:0] sbus_out;
    dc614_srk dut(.qd_clk_l(qd),.wbus_h(8'h00),.rot_h(rot),.wmuxz_h(wmuxz),
        .dsize_h(2'b10),.shf_l(shift_l),.pri_l(primary_l),.sec_l(secondary_l),
        .sbus_h(sbus),.sbus_out_h(sbus_out));
    task load(input [5:0] order,input [7:0] value);
        begin
            rot=order;sbus=value;#1;qd=1;#1;qd=0;#1;
        end
    endtask
    initial begin
        // Table 2-55: ASL.R.P depends on PL alone, even when SL is nonzero.
        load(`UC_ROT_OLIT0_SL_LIT,8'd4);
        load(`UC_ROT_OLIT0_PL_LIT,8'd0);
        rot=`UC_ROT_ASL_R_P;#1;
        if(shift_l!==5'h1f || primary_l!==2'b00 || secondary_l!==6'h0b || sbus_out!==8'hff)
            $fatal(1,"ASL.R.P zero position with nonzero SL");
        load(`UC_ROT_OLIT0_PL_LIT,8'd7);
        rot=`UC_ROT_ASL_R_P;#1;
        if(shift_l!==5'h06)$fatal(1,"ASL.R.P used SL instead of PL alone");
        // DC614 p.320: the upper bits identify a byte, so shift by 8*n.
        rot=`UC_ROT_PL_MSS;
        for(integer n=0;n<4;n=n+1)begin
            wmuxz=~(4'b0001<<n); #1;
            if(shift_l!==~(5'(n*8)))$fatal(1,"PL<-MSS byte %0d shift %b",n,shift_l);
            for(integer b=0;b<8;b=b+1)begin
                sbus=8'b1<<b; #1; qd=1; #1; qd=0; #1;
                if(dut.pl_q!==6'(n*8+b))$fatal(1,"PL<-MSS bit %0d",n*8+b);
            end
        end
        $display("PASS: SRK arithmetic shift and most-significant-bit location");$finish;
    end
endmodule
