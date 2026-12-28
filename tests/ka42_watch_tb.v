`timescale 1ns/1ps
module ka42_watch_tb;
    reg clk=0, tick_us=0, valid=0, write=0;
    reg [31:0] address;
    reg [9:0] wdata;
    reg [1:0] size=1;
    wire ready;
    wire [31:0] rdata;
    ka42_watch dut(.*);
    task tick;
        begin #1 clk=1; #1 clk=0; end
    endtask
    task put(input integer slot, input [7:0] value);
        begin
            address='h200b0000 + 4*slot;
            wdata={value,2'b0};
            valid=1; write=1;
            tick();
            if (ready !== 1) $fatal(1,"write %d", slot);
            valid=0; write=0;
        end
    endtask
    task check(input integer slot, input [7:0] value);
        begin
            address='h200b0000 + 4*slot;
            valid=1; write=0;
            #1;
            if (ready !== 1 || rdata !== {22'b0,value,2'b0})
                $fatal(1,"watch slot %d expected %h observed %h",slot,value,rdata);
            tick();
            valid=0;
        end
    endtask
    integer i;
    initial begin
        check(13,0);
        check(13,128);
        for (i=14;i<256;i=i+1) put(i,i^'ha5);
        for (i=14;i<256;i=i+1) check(i,i^'ha5);
        put(14,8'hff);
        address='h200b0038; size=0; wdata=0; valid=1; write=1; tick();
        size=1; check(14,8'hc0);
        address='h200b0039; size=0; #1;
        if (rdata !== 3) $fatal(1,"high byte");
        address='h200b0400; #1;
        if (ready !== 0) $fatal(1,"NVRAM alias");
        size=1;
        // Program a leap day boundary in packed BCD, then read in binary.
        put(11,8'h82);
        put(9,8'h24); put(8,2); put(7,8'h28); put(6,7);
        put(4,8'h23); put(2,8'h59); put(0,8'h59);
        tick_us=1; repeat (3) tick(); tick_us=0;
        check(0,8'h59);
        put(11,2);
        tick_us=1; repeat (999756) tick(); tick_us=0;
        check(10,8'h80);
        tick_us=1; repeat (244) tick(); tick_us=0;
        check(10,0); check(12,16); check(12,0);
        check(0,0); check(2,0); check(4,0); check(6,1); check(7,8'h29);
        put(11,4); check(4,12); check(7,29); check(9,24);
        check(14,8'hc0);
        $display("PASS KA42 watch clock, leap day, read-clear flags, byte lanes and 242 NVRAM slots");
        $finish;
    end
endmodule
