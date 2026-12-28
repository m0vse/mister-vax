`timescale 1ns/1ps
module cvax_useq_tb;
    reg clk = 0, reset = 1, stall = 0, trap = 0;
    reg [12:0] seq = 0;
    reg [1:0] at, dl;
    reg [2:0] utest = 7;
    wire [10:0] upc, fetch;
    wire dispatch, illegal;
    wire [4:0] bcs;
    cvax_useq dut(clk, reset, stall, seq, at, dl, 11'h542, utest,
                  trap, 11'h120, 3'd3, upc, fetch, dispatch, illegal, bcs);
    task step(input [12:0] op, input [10:0] expected);
        begin
            seq = op;
            #2;
            if (fetch !== expected) $fatal(1,"pc=%h op=%h fetch=%h expected=%h",upc,op,fetch,expected);
            clk = 1;
            #2 clk = 0;
            if (upc !== expected) $fatal(1,"CMAB mismatch");
        end
    endtask
    integer i, j, k;
    reg take;
    initial begin
        step(13'hfff,0);
        reset = 0;
        step(13'h37f,11'h37f);
        stall = 1;
        step(13'h810,11'h37f);
        stall = 0;
        step(13'h810,11'h10);
        // A stalled return must neither pop nor override a pending trap.
        stall = 1;
        step(13'h1200,11'h10);
        trap = 1;
        step(13'h1200,11'h126);
        trap = 0;
        stall = 0;
        step(13'h1200,11'h10);
        step(13'h1200,11'h300);
        if (dut.top !== 0) $fatal(1,"unbalanced stack");
        // A trap during CALL must push only the interrupted microaddress.
        trap = 1;
        step(13'hfff,11'h126);
        trap = 0;
        step(13'h1200,11'h300);
        if (dut.top !== 0) $fatal(1,"trap and CALL double push");
        for (i=1;i<=9;i=i+1) step(13'h800+i*8,i*8);
        for (i=8;i>=1;i=i-1) step(13'h1200,i*8+1);
        for (i=0;i<32;i=i+1) begin
            for (j=0;j<16 && i!=4;j=j+1) begin
                {at,dl}=j[3:0];
                for (k=0;k<8;k=k+1) begin
                    utest=k[2:0];
                    step(13'h215,11'h215);
                    case (i)
                        8: take=1;
                        10: take=at>0 && dl<3;
                        11: take=at>0;
                        12: take=at==2 && dl<3;
                        13: take=at==2;
                        14: take=at<2;
                        15: take=dl<3;
                        default: take=0;
                    endcase
                    if (i==8 || (i>=10 && i<=15))
                        step(13'h1025+i*128,take ? 11'h542 : 11'h225);
                    else if (i>=16 && i!=20 && i!=31)
                        step(13'h1025+i*128,11'h225 | (k<<1));
                    else
                        step(13'h1025+i*128,11'h215);
                    if (dispatch !== take || bcs !== i[4:0] ||
                        illegal !== (i<8 || i==9 || i==20 || i==31))
                        $fatal(1,"decode %h",i);
                end
            end
        end
        $display("PASS CVAX sequencer, stack wrap, stall, trap, BCS, AT/DL and UTEST");
        $finish;
    end
endmodule
