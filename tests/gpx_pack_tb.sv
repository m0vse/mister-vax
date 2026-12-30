`timescale 1ns/1ps
module gpx_pack_tb;
    reg clk=0, reset=1, valid=0, last=0, accept=0;
    reg [15:0] data=0;
    wire take,push,empty,pop,pixel_valid;
    wire [3:0] pixel;
    wire [15:0] encoded;
    reg [15:0] fifo[0:15];
    integer wr=0,rd=0,n=0,received=0;
    gpx_pack encoder(clk,reset,1'b1,1'b1,1'b0,valid,last,data,take,push,encoded,empty);
    gpx_unpack decoder(clk,reset,1'b1,rd<wr,accept,fifo[rd],pop,pixel_valid,pixel);
    function [3:0] colour(input integer index);
        if (index==0) colour=1;
        else if (index<4) colour=2;
        else if (index<302) colour=3;
        else colour=4;
    endfunction
    always #1 clk=!clk;
    always @(posedge clk) if (!reset) begin
        if (push) begin
            if (wr==0 && encoded!==16'h1221) $fatal(1,"short run %h",encoded);
            if (wr==1 && encoded!==16'h8b33) $fatal(1,"long run %h",encoded);
            if (wr==2 && encoded!==16'h8412) $fatal(1,"partial flush %h",encoded);
            fifo[wr]<=encoded; wr<=wr+1;
        end
        if (take) n<=n+1;
        if (pop) rd<=rd+1;
        if (accept && pixel_valid) begin
            if (pixel!==colour(received)) $fatal(1,"pixel %d got %h",received,pixel);
            received<=received+1;
        end
    end
    initial begin
        @(negedge clk); reset=0;
        for (integer cycle=0;cycle<1200 && received<303;cycle++) begin
            valid=n<303;
            data=colour(n);
            last=n==302;
            accept=cycle%4!=2;
            @(negedge clk);
        end
        if (n!=303 || received!=303 || wr!=3 || !empty) $fatal(1,"stalled stream");
        $display("PASS GPX compressed stream with short and extended counts, stalls and partial flush");
        $finish;
    end
endmodule
