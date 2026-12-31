`timescale 1ns/1ps
module ka42_cache_tb;
    reg clk=0,reset=1,valid=0,write=0,dma_store=0;
    reg [31:0] address,wdata;
    reg [1:0] size=2;
    wire ready,waiting,enabled,force_parity;
    wire [31:0] rdata;
    reg [63:0] ram_line=64'h01234567_89abcdef;
    wire [63:0] read_line;
    ka42_cache dut(.*,.dma_cross(1'b0),.dma_index(12'd0));
    task tick;
        begin #1 clk=1; #1 clk=0; #1; end
    endtask
    task store(input [31:0] addr,data);
        begin
            valid=1; write=1; address=addr; wdata=data;
            tick(); valid=0; write=0;
        end
    endtask
    task read_check(input [31:0] addr,expected,input hit);
        begin
            valid=1; address=addr; #1;
            if (!waiting || ready) $fatal(1,"lookup %h",addr);
            tick();
            if (waiting || ready!==hit || (hit && rdata!==expected))
                $fatal(1,"address %h hit %b data %h",addr,ready,rdata);
            tick(); valid=0;
        end
    endtask
    initial begin
        tick(); reset=0;
        store('h20084000,1);
        store('h10000000,'haaaaaaaa);
        read_check('h10010000,'ha0040000,1);
        store('h10000000,'h01010101);
        read_check('h10010000,'h50040000,1);
        store('h10010004,'h55500);
        read_check('h10010000,'h50040000,1);
        store('h20084000,0);
        store('h10000000,0);
        read_check('h10010000,'ha0000000,1);
        store('h20084000,2);
        if (!force_parity || enabled) $fatal(1,"force parity");
        store('h20084000,'h30);
        read_check('h8000,0,0);
        read_check('h8004,'h01234567,1);
        read_check('h8000,'h89abcdef,1);
        store('h20084000,0);
        store('h8000,0);
        store('h20084000,'h30);
        read_check('h8000,'h89abcdef,1);
        read_check('h1008000,0,0);
        read_check('h1008000,'h89abcdef,1);
        read_check('h8000,0,0);
        dma_store=1; tick(); dma_store=0;
        read_check('h8000,0,0);
        read_check('h10000,0,0);
        read_check('h10008,0,0);
        store('h10006,'h01234567);
        read_check('h10008,0,0);
        read_check('h10004,0,0);
        // A primary refill copies both halves. Reading the untouched
        // word first must not revalidate stale bytes in its neighbour.
        store('h10007,'h12345678);
        ram_line=64'h78234567_89abcdef;
        read_check('h10000,0,0);
        read_check('h10004,'h78234567,1);
        ram_line=64'h01234567_89123456;
        read_check('h1000c,0,0);
        read_check('h10008,'h89123456,1);
        store('h10004,'hdeadbeef);
        store('h20084000,1);
        read_check('h10000004,'hdeadbeef,1);
        $display("PASS KA42 cache diagnostic parity, tags, fills, bypass, collision and DMA");
        $finish;
    end
endmodule
