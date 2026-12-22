`timescale 1ns/1ps
// DC630 INT pp.150-151: isolated register subset, not interrupt arbitration.
module psl_registers_tb;
    reg reset=1,mclk=0,bclk=1,en=1;
    reg [5:0] control=2;
    reg [31:0] data=0;
    wire [31:0] out;
    ka750_psl dut(reset,mclk,bclk,en,control,data,out);
    task select(input [5:0] code);
        begin control=code;#2;mclk=1;#2;mclk=0;#2;end
    endtask
    task tick;begin bclk=0;#2;bclk=1;#2;end endtask
    initial begin
        #2;reset=0;select(0);data=32'h06c90000;tick;
        select(4);if(out!==32'hfee9ffff)$fatal(1,"INT PSL field readback %h",out);
        // PSW writes leave INT's high PSL fields alone.
        select(1);data=0;tick;select(4);
        if(out!==32'hfee9ffff)$fatal(1,"PSW changed high PSL fields");
        select(6'h35);data=32'h01000000;tick;select(4);
        if(out[26:22]!==5'b00110)$fatal(1,"Previous mode must receive old current mode");
        select(6'h31);data=32'h00c00000;tick;select(4);
        if(out[26:22]!==5'b00111)$fatal(1,"Previous mode write");
        en=0;select(0);data=0;tick;select(4);
        if(out[26:22]!==5'b00111)$fatal(1,"Disabled D clock changed PSL");
        en=1;select(6'h38);data=32'h05000000;tick;select(6'h3a);
        if(out[26:24]!==5)$fatal(1,"ASTLVL write/read");
        select(2);if(out!==32'hffffffff)$fatal(1,"INT bus did not release");
        $display("PASS: INT PSL fields, previous/current mode, PSW isolation and clock gating");$finish;
    end
endmodule
