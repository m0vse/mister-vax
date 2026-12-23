`timescale 1ns/1ps
module tu58_ddram_tb;
    reg clk=0,reset=1;
    always #5 clk=~clk;
    reg invalidate=0,download_write=0,media_request=0;
    reg [17:0] download_address=0,media_address=0;
    reg [7:0] download_data=0;
    wire download_wait,media_ready;
    wire [7:0] media_data;
    wire b_busy,b_ready,b_rd,b_we;
    wire [28:0] b_address,address;
    wire [63:0] b_din,din,dout;
    wire [7:0] b_be,be;
    reg a_rd=0,a_we=0;
    wire a_busy,a_ready,busy,ready,rd,we;
    reg [28:0] a_address=29'h6000000;
    reg [63:0] a_din=64'h0123456789abcdef;
    mister_tu58_ddram tape(.clk(clk),.power_reset(reset),.invalidate(invalidate),
        .download_write(download_write),.download_address(download_address),.download_data(download_data),
        .download_wait(download_wait),.media_request(media_request),.media_address(media_address),
        .media_ready(media_ready),.media_data(media_data),.busy(b_busy),.dout(dout),.dout_ready(b_ready),
        .address(b_address),.din(b_din),.be(b_be),.rd(b_rd),.we(b_we));
    mister_ddram_mux mux(.clk(clk),.reset(reset),.a_address(a_address),.a_din(a_din),.a_be(8'hff),
        .a_rd(a_rd),.a_we(a_we),.a_busy(a_busy),.a_ready(a_ready),
        .b_address(b_address),.b_din(b_din),.b_be(b_be),.b_rd(b_rd),.b_we(b_we),
        .b_busy(b_busy),.b_ready(b_ready),.busy(busy),.dout_ready(ready),
        .address(address),.din(din),.be(be),.rd(rd),.we(we));
    mister_ddram_model ddr(.clk(clk),.reset(reset),.address(address),.burst_count(8'd1),.be(be),
        .rd(rd),.we(we),.din(din),.busy(busy),.dout(dout),.dout_ready(ready));
    task tick;@(negedge clk);endtask
    task put(input [17:0] addr,input [7:0] data);
        begin
            while(download_wait)tick;
            download_address=addr;download_data=data;download_write=1;
            tick;download_write=0;while(download_wait)tick;
        end
    endtask
    task get(input [17:0] addr,input [7:0] expected);
        begin
            media_address=addr;media_request=1;tick;
            while(!media_ready)tick;
            if(media_data!==expected)$fatal(1,"Media byte %h expected %h actual %h",addr,expected,media_data);
            media_request=0;tick;
        end
    endtask
    integer i;
    integer reads=0;
    always @(posedge clk)if(rd && !busy)reads<=reads+1;
    initial begin
        repeat(3)tick;reset=0;invalidate=1;
        // Compete with guest writes during the HPS transfer.
        fork
            begin
                a_we=1;
                do @(posedge clk);while(a_busy);
                tick;a_we=0;
            end
            begin
                for(i=0;i<16;i=i+1)put(i,8'h80+i);
                put(18'h3ffff,8'h5a);
            end
        join
        invalidate=0;tick;
        if(ddr.memory[0]!==64'h0123456789abcdef)$fatal(1,"Guest RAM corrupted");
        for(i=0;i<16;i=i+1)get(i,8'h80+i);
        if(reads!=2)$fatal(1,"Cache failed to reuse eight-byte words");
        // Overlap guest read with a cache miss and check both responses.
        fork
            begin
                a_rd=1;
                do @(posedge clk);while(a_busy);
                tick;a_rd=0;
                while(!a_ready)tick;
                if(dout!==64'h0123456789abcdef)$fatal(1,"Guest read response misrouted");
            end
            get(18'h3ffff,8'h5a);
        join
        invalidate=1;tick;put(18'h3ffff,8'ha5);
        invalidate=0;tick;get(18'h3ffff,8'ha5);
        $display("PASS: DDR TU58 byte lanes, cache hits/misses, last byte, replacement and concurrent guest transactions");$finish;
    end
    initial begin #100000;$fatal(1,"DDR tape timeout");end
endmodule
