`timescale 1ns/1ps
module scratchpad_ram_tb;
    reg [3:0] a=0,d=0;
    reg cs=1,we=1;
    wire [3:0] q;
    integer i;
    ram_16x4 dut(a,d,q,we,cs);
    initial begin
        #2;cs=0;we=0;#2;
        if(q!==4'hf) $fatal(1,"74S189 must release output during write");
        for(i=0;i<16;i=i+1) begin a=i;d=i^4'ha;#2;end
        we=1;#2;
        for(i=0;i<16;i=i+1) begin
            a=i;#2;if(q!==((~(i^10))&15)) $fatal(1,"74S189 asynchronous address/data write mismatch");
        end
        a=3;we=0;d=1;#2;d=6;#2;we=1;#2;
        if(q!==4'h9) $fatal(1,"74S189 must retain final write data");
        cs=1;we=0;d=0;#2;
        if(q!==4'hf) $fatal(1,"74S189 deselected output");
        cs=0;we=1;#2;
        if(q!==4'h9) $fatal(1,"74S189 deselected write changed storage");
        $display("PASS: 74S189 write window, all addresses, read polarity and output disable");$finish;
    end
endmodule
