`timescale 1ns/1ps
module cvax_cache_tb;
    reg clk=0, reset=1, flush=0, lookup=1, commit=1, instruction=0,
        locked=0, write=0, dma=0, bus_error=0;
    reg [7:0] cadr=8'hfc;
    reg [28:0] address=0;
    reg [1:0] size=2;
    reg [31:0] wdata=0;
    reg [63:0] line_in=64'h77665544_33221100;
    wire hit,last_miss;
    wire [63:0] line_out;
    wire [31:0] rdata;
    wire [1:0] parity_fault;
    cvax_cache dut(.*);
    task tick;
        begin #1 clk=1; #1 clk=0; #1; end
    endtask
    task check(input bit expected_hit, input [31:0] data=0);
        begin
            #1;
            if (hit!==expected_hit || (hit && rdata!==data))
                $fatal(1,"addr %h CADR %h hit %b data %h expected %b %h",address,cadr,hit,rdata,expected_hit,data);
        end
    endtask
    initial begin
        tick(); reset=0;
        // Select each set explicitly to exercise the whole 1 KiB.
        for(integer i=0;i<128;i++) begin
            cadr=i<64 ? 8'h7c : 8'hbc;
            address=29'(8*i);
            line_in={~i,i};
            check(0); tick();
            if (!last_miss) $fatal(1,"MSER miss");
        end
        cadr=8'hfc;
        for(integer i=0;i<128;i++) begin
            address=29'(8*i); check(1,i);
            address[2]=1; check(1,~i); tick();
            if (last_miss) $fatal(1,"MSER hit");
        end
        // Shared I/D data, write-through without allocation and byte lanes.
        address=0; write=1; size=0; wdata='hde; tick();
        address=2; size=1; wdata='h1234; tick();
        write=0; instruction=1; size=2; address=0; check(1,'h123400de);
        address=4; check(1,-1);
        instruction=0; write=1; address='h10000000; tick(); write=0; check(0);
        // Noncommitting stalls, locked reads, failed fills and I/O.
        commit=0; tick(); commit=1; check(0);
        locked=1; tick(); locked=0; check(0);
        bus_error=1; tick(); bus_error=0; check(0);
        lookup=0; tick(); lookup=1; check(0);
        line_in=64'h77665544_33221100; tick(); check(1,'h33221100);
        locked=1; check(0); locked=0;
        address[2:0]=3; size=1; check(1,'h4433);
        size=2; check(1,'h66554433);
        address[2:0]=6; check(0);
        // DMA invalidates only matching tags, including a boundary store.
        address=8; check(1,1);
        address=16; check(1,2);
        address=15; size=1; dma=1; write=1; tick(); dma=0; write=0;
        address=8; check(0); address=16; check(0);
        address=520; size=2; check(1,65);
        flush=1; tick(); flush=0; check(0);
        cadr=8'hec; tick(); check(0);
        instruction=1; check(0); tick(); check(1,'h33221100);
        instruction=0; write=1; tick(); write=0;
        instruction=1; check(0);
        cadr=8'hdc; tick(); instruction=0; check(0);
        tick(); check(1,'h33221100);
        cadr=8'h0c; check(0);
        // Wrong parity injection on allocation, followed by a demand read.
        cadr=8'hfe; address=32; tick(); cadr=8'hfc; check(0);
        if (parity_fault!==3) $fatal(1,"parity %b",parity_fault);
        tick(); check(0);
        if (parity_fault!==0 || dut.valid0 || dut.valid1) $fatal(1,"parity flush");
        $display("PASS CVAX 1 KiB I/D cache, both sets, write-through, bypass, DMA, MSER and parity");
        $finish;
    end
endmodule
