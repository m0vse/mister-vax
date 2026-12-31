`timescale 1ns/1ps
module ka42_spx_tb;
    reg clk=0,reset=1,valid=0,write=0;
    reg [31:0] address=0,data=0;
    wire ready,request,store;
    wire [31:0] q;
    wire [21:0] ptr;
    wire [7:0] value;
    reg [7:0] pixels[0:2621439];
    integer cycles=0,writes=0;
    wire ack=cycles%3!=1;
    ka42_spx dut(clk,reset,valid,write,address,data,ready,q,
                 request,store,ptr,value,ack,pixels[ptr]);
    always @(posedge clk) begin
        cycles<=cycles+1;
        if(cycles>500) $fatal(1,"SPX timeout");
        if(request && store && ack) begin
            pixels[ptr]<=value; writes<=writes+1;
        end
    end
    task tick;
        begin #1 clk=1; #1 clk=0; #1; end
    endtask
    task put(input [11:0] offset,input [31:0] d);
        begin
            address={20'h39302,offset}; valid=1; write=1; data=d; #1;
            if(!ready) $fatal(1,"SPX register %h",address);
            tick(); valid=0; write=0;
        end
    endtask
    task rect(input integer x,y,x1,y1);
        begin
            put('h1d0,x<<16); put('h1d4,y<<16);
            put('h1d8,x1<<16); put('h1dc,y1<<16);
            put('h1e0,y*1280+x);
        end
    endtask
    task finish_op(input integer count);
        begin
            address='h39b00018; valid=1; write=1; data='1; #1;
            if(!ready || q!==0) $fatal(1,"missing busy");
            tick(); write=0;
            while(q!==2) tick();
            if(writes!=count || request) $fatal(1,"SPX writes %d",writes);
            valid=0;
        end
    endtask
    localparam integer FONT=1280*1024;
    integer i;
    initial begin
        tick(); reset=0;
        pixels[FONT]=0;
        put('h1ec,'h84884608); put('h1e8,{16'd1280,16'd1280});
        put('h260,'ha5a5a5a5); rect(1276,1022,1280,1024);
        put('h1fc,'h2019); finish_op(8);
        for(i=0;i<4;i=i+1)
            if(pixels[FONT-4+i]!==8'ha5 || pixels[FONT-1284+i]!==8'ha5)
                $fatal(1,"fill at lower right");
        if(pixels[FONT]!==0) $fatal(1,"fill overflow");
        // Copy down and right in place with both end points exclusive.
        for(i=0;i<4;i=i+1) begin pixels[i]=i; pixels[1280+i]=i+4; end
        put('h1ec,'h8488464b); rect(5,3,1,1);
        put('h1e4,2564); put('h270,'h00112003);
        put('h1fc,'h201a); finish_op(16);
        for(i=0;i<4;i=i+1)
            if(pixels[1281+i]!==i || pixels[2561+i]!==i+4)
                $fatal(1,"overlap at %d",i);
        // Off-screen glyph with its own stride, 00/ff per source pixel.
        pixels[FONT]=0; pixels[FONT+1]='hff;
        pixels[FONT+2]='hff; pixels[FONT+3]=0;
        put('h1ec,'h84884648); rect(2,4,4,6);
        put('h1e4,FONT); put('h1e8,{16'd2,16'd1280});
        put('h264,'h12121212); put('h270,'h20142003);
        put('h1fc,'h201a); finish_op(20);
        if({pixels[5122],pixels[5123],pixels[6402],pixels[6403]}!==32'h12a5a512)
            $fatal(1,"glyph");
        rect(2,4,2,6); put('h1fc,'h2019);
        if(request) $fatal(1,"empty rectangle");
        $display("PASS SPX fill, reverse overlapping copy, font expansion and stalls");
        $finish;
    end
endmodule
