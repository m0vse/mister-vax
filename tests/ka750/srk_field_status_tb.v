`timescale 1ns/1ps
// DC614 Tables 3/4, status for extract and right-rotate functions.
module srk_field_status_tb;
    reg clk=0;
    reg [7:0] wb=0,sbus=0;
    reg [5:0] rot=0;
    wire [1:0] status;
    dc614_srk dut(.qd_clk_l(clk),.wbus_h(wb),.rot_h(rot),.wmuxz_h(4'b0),
        .dsize_h(2'b0),.sta_h(status),.sbus_h(sbus));
    task load(input [5:0] func,input [5:0] value);
        begin rot=func;wb={2'b0,value};#1;clk=1;#1;clk=0;#1;end
    endtask
    reg [1:0] expected;
    initial begin
        for(integer p=0;p<64;p=p+1) begin
            load(6'h2f,p);
            for(integer s=0;s<64;s=s+1) begin
                load(6'h2d,s);
                expected={s==0,((p&31)+s)>32};
                rot=6'h06;#1;
                if(status!==expected)
                    $fatal(1,"SRK PL=%0d SL=%0d field status=%b expected=%b",p,s,status,expected);
            end
        end
        for(integer value=0;value<256;value=value+1) begin
            sbus=value;wb=value;
            for(integer f=16;f<32;f=f+1) begin
                rot=f;#1;
                if((f&4)==0) expected={sbus[3:0]!=0,sbus[3:0]!=11 && sbus[3:0]!=13};
                else expected={wb!=32 && wb!=43 && wb!=45,wb!=45};
                if(status!==expected)
                    $fatal(1,"SRK sign status ROT=%0d input=%h status=%b expected=%b",f,wb,status,expected);
            end
        end
        $display("PASS: SRK all 4096 PL/SL field and sign-status combinations");$finish;
    end
endmodule
