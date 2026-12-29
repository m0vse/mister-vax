`timescale 1ns/1ps
module ka42_dz_tb;
    reg clk=0,reset=1,valid=0,write=0,rx_valid=0;
    reg [31:0] address=0;
    reg [15:0] wdata=0;
    reg [1:0] size=1,rx_channel=3;
    reg [7:0] rx_data=0;
    wire ready,clear,tx_ready,rx_ready,rx_accept,tx_valid;
    wire [31:0] rdata;
    wire [63:0] lines;
    wire [1:0] tx_channel;
    wire [7:0] tx_data;
    ka42_dz dut(.*);
    localparam BASE=32'h200a0000;
    task tick;
        begin #2 clk=1; #2 clk=0; end
    endtask
    task put(input [3:0] offset,input [15:0] value);
        begin
            valid=1; write=1; address=BASE+offset; wdata=value; #1;
            if (!ready || tx_valid) $fatal(1,"unexpected external transmit");
            tick(); valid=0; write=0;
        end
    endtask
    task get(input [15:0] expected);
        begin
            valid=1; address=BASE+4; #1;
            if (!ready || rdata!==expected || rx_ready!==expected[15])
                $fatal(1,"RBUF %h expected %h",rdata,expected);
            tick(); valid=0;
        end
    endtask
    integer i;
    initial begin
        tick(); reset=0;
        put(0,'h28);
        put(4,'h1c1b);
        put(8,8);
        for(i=0;i<67;i=i+1) begin
            if (!tx_ready) $fatal(1,"transmitter stalled");
            put(12,33+i);
            repeat(16) tick();
        end
        put(0,'h20);
        if (rx_accept) $fatal(1,"accepted byte into full silo");
        for(i=0;i<64;i=i+1) get('h8321+i);
        get('hc361);
        get(0);
        // Exercise host backpressure and wrap both pointers.
        rx_valid=1;
        for(i=0;i<64;i=i+1) begin
            rx_data=i; #1;
            if (!rx_accept) $fatal(1,"host byte %d refused",i);
            tick();
        end
        if (rx_accept) $fatal(1,"missing receive backpressure");
        rx_valid=0;
        for(i=0;i<64;i=i+1) get('h8300+i);
        rx_valid=1; tick(); rx_valid=0;
        put(0,'h10);
        get(0);
        if (lines || tx_ready || rx_accept) $fatal(1,"CLR");
        $display("PASS DZ 64-word silo, overrun, wrap, host backpressure and clear");
        $finish;
    end
endmodule
