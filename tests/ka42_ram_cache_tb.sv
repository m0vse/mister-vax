`timescale 1ns/1ps
module ka42_ram_cache_tb;
    reg flush_fetch=0;
    reg [25:0] fetch_address=0;
    wire [47:0] instruction;
    reg access=1, clk=0, reset=0, cache_enabled=1, advance=0, writing=0;
    reg [25:0] address;
    wire [31:0] rdata;
    wire [28:0] addr;
    wire rd,we,complete;
    wire [7:0] be;
    wire [63:0] din;
    reg [63:0] ram[0:8193],dout;
    reg valid=0;
    integer reads=0,writes=0;
    ka42_ddr dut(.memory_code(3'd7),.clk(clk),.reset(reset),.cache_enabled(cache_enabled),
        .download(1'b0),.loader_wr(1'b0),.loader_addr(27'd0),.loader_data(8'd0),
        .primary_hit(1'b0),.primary_data(64'd0),
        .flush_fetch(flush_fetch),.fetch_needed(1'b1),.fetch_address(fetch_address),
        .instruction(instruction),.access(access),.writing(writing),.address(address),
        .size(2'd2),.wdata(32'h11223344),.rdata(rdata),.ram_line(),.advance(advance),
        .busy(1'b0),.valid(valid),.dout(dout),.rd(rd),.we(we),.addr(addr),
        .din(din),.be(be),.complete(complete));
    always @(posedge clk) begin
        valid<=rd;
        if (rd) begin reads<=reads+1; dout<=ram[addr[13:0]]; end
        if (we) begin
            writes<=writes+1;
            for (integer i=0;i<8;i=i+1)
                if (be[i]) ram[addr[13:0]][i*8+:8]<=din[i*8+:8];
        end
    end
    task tick;
        begin #1 clk=1; #1 clk=0; end
    endtask
    task request(input [25:0] a, input wr, input [31:0] expected, input integer beats);
        integer prior_reads,i;
        begin
            prior_reads=reads;
            address=a; writing=wr;
            for(i=0;i<24 && !complete;i=i+1) tick();
            if (!complete || (!wr && expected!==rdata) || reads-prior_reads!=beats)
                $fatal(1,"address %h got %h beats %d",a,rdata,reads-prior_reads);
            advance=1; tick(); advance=0;
        end
    endtask
    task rom_refill;
        integer before_reads;
        begin
            before_reads=reads;
            // Offset four requires both beats of the six-byte window.
            repeat (8) begin
                if (complete!==0) $fatal(1,"ROM refill released too early");
                tick();
            end
            if (!complete || reads!=before_reads+2 || instruction!==48'h090807060504)
                $fatal(1,"ROM refill %h reads %0d",instruction,reads-before_reads);
        end
    endtask
    initial begin
        // Skip the long boot sweep and invalidate just the entries in use.
        tick();
        dut.ram_cache.lines[0]=0; dut.ram_cache.lines[1]=0;
        dut.state=2; dut.loaded=1; dut.hit0=0; dut.hit1=0;
        ram[0]=64'h0706050403020100; ram[1]=64'h0f0e0d0c0b0a0908;
        ram[8193]=64'hdeadbeef;
        request(6,0,32'h09080706,2); // one fetch and one data miss
        request(6,0,32'h09080706,0);
        request('h10008,0,'hdeadbeef,1);
        request(8,0,'h0b0a0908,1);
        request(6,1,0,0);
        if (writes!=2) $fatal(1,"split write");
        request(6,0,'h11223344,2);
        cache_enabled=0;
        request(8,0,'h0b0a1122,1);
        request(8,1,0,0);
        cache_enabled=1;
        request(8,0,'h11223344,1);
        request(8,0,'h11223344,0);
        access=0; advance=1;
        for (integer i=0;i<32;i=i+1) begin
            advance=(i%3)!=0;
            tick();
            if (!complete || rd || we) $fatal(1,"resident instruction should need no extra cycles");
        end
        advance=0;
        ram[0]=64'h0706050403020100; ram[1]=64'h0f0e0d0c0b0a0908;
        fetch_address=26'h2100004; #1;
        rom_refill();
        // Stalling a redirect cannot discard the instruction under it.
        flush_fetch=1; tick();
        if (!complete || rd) $fatal(1,"uncommitted branch flushed window");
        advance=1; tick(); advance=0; flush_fetch=0;
        rom_refill();
        $display("PASS KA42 branch flush, stalled redirect and ROM refill time");
        $display("PASS KA42 RAM cache fills, collisions, split writes and bypass");
        $finish;
    end
endmodule
