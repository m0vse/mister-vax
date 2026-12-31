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
    ka42_spx dut(clk,reset,valid,write,address,data,2'd2,ready,q,
                 request,store,ptr,value,ack,pixels[ptr]);
    always @(posedge clk) begin
        cycles<=cycles+1;
        if(cycles>2000) $fatal(1,"SPX timeout");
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
        put('h260,'hffffffff); rect(16,16,32,32);
        put('h1fc,'h91); finish_op(264);
        if(pixels[16*1280+16]!==8'hff || pixels[31*1280+31]!==8'hff)
            $fatal(1,"native SPGFX fill");
        put('h260,'ha5a5a5a5);
        // Copy down and right in place with both end points exclusive.
        for(i=0;i<4;i=i+1) begin pixels[i]=i; pixels[1280+i]=i+4; end
        put('h1ec,'h8488464b); rect(5,3,1,1);
        put('h1e4,2564); put('h270,'h00112003);
        put('h1fc,'h201a); finish_op(272);
        for(i=0;i<4;i=i+1)
            if(pixels[1281+i]!==i || pixels[2561+i]!==i+4)
                $fatal(1,"overlap at %d",i);
        // Off-screen glyph with its own stride, 00/ff per source pixel.
        pixels[FONT]=0; pixels[FONT+1]='hff;
        pixels[FONT+2]='hff; pixels[FONT+3]=0;
        put('h1ec,'h84884648); rect(2,4,4,6);
        put('h1e4,FONT); put('h1e8,{16'd2,16'd1280});
        put('h264,'h12121212); put('h270,'h20142003);
        put('h1fc,'h201a); finish_op(276);
        if({pixels[5122],pixels[5123],pixels[6402],pixels[6403]}!==32'h12a5a512)
            $fatal(1,"glyph");
        rect(2,4,2,6); put('h1fc,'h2019);
        if(request) $fatal(1,"empty rectangle");
        put('h1ec,'h84884628); put('h1c0,0); put('h1c4,'h00100010);
        put('h260,'h77); rect(8,8,24,24); put('h1fc,'h91); finish_op(340);
        if(pixels[15*1280+15]!==8'h77 || pixels[16*1280+16]!==8'hff)
            $fatal(1,"SPGFX clipping");
        rect(0,0,4,1);
        put('h1ec,'h848a4608); put('h1f0,'h80402010); put('h260,'hff);
        put('h1fc,'h91); finish_op(344);
        if({pixels[3],pixels[2],pixels[1],pixels[0]}!==32'h80402010)
            $fatal(1,"SPX plane lanes");
        put('h1ec,'h848c4608); put('h260,'hcc);
        rect(0,0,1,1);
        for(i=0;i<16;i=i+1) begin
            pixels[0]='haa;
            put('h270,'h20272000+i); put('h1fc,'h91); finish_op(345+i);
            if(pixels[0]!=={2{i[0],i[1],i[2],i[3]}})
                $fatal(1,"SPX raster operation %d",i);
        end
        put('h1ec,'h85884648); put('h1f4,'h01020408);
        put('h1e8,'h05000500); put('h1e4,0); put('h270,'h00272003);
        for(i=0;i<4;i=i+1) pixels[i]=8'hff;
        rect(0,1,4,2); put('h1fc,'ha9); finish_op(364);
        if({pixels[1283],pixels[1282],pixels[1281],pixels[1280]}!==32'h01020408)
            $fatal(1,"SPX destination mask");
        put('h1ec,'h84884648); put('h19c,'h04);
        put('h260,'haa); put('h264,'h55);
        pixels[0]=1; pixels[1]=4; pixels[2]=6; pixels[3]=8;
        put('h268,'h202223b6); put('h1fc,'ha9); finish_op(368);
        if({pixels[1283],pixels[1282],pixels[1281],pixels[1280]}!==32'h00aaaa00)
            $fatal(1,"SPX selected plane");
        put('h268,'h202223b8); put('h1fc,'ha9); finish_op(372);
        if({pixels[1283],pixels[1282],pixels[1281],pixels[1280]}!==32'h55aaaa55)
            $fatal(1,"SPX opaque expansion");
        put('h1ec,'h84888609); put('h270,'h2010200f);
        put('h1c8,'h00010000); put('h1cc,'hffff0000);
        rect(32,0,16,3); pixels[15]=0; pixels[32]=0;
        put('h1fc,'h2019); finish_op(426);
        if(pixels[15]!==0 || pixels[16]!==255 || pixels[31]!==255 ||
           pixels[32]!==0 || pixels[2574]!==255 || pixels[2593]!==255)
            $fatal(1,"SPX expanding trapezoid");
        put('h1ec,'h84888608); put('h1c8,'h000200b0); put('h1cc,'h000200b0);
        put('h1d0,'h0010ffff); put('h1d8,'h0020ffff);
        put('h1d4,'h00000050); put('h1dc,'h0004007c); put('h1e0,16);
        pixels[3864]=0; pixels[3880]=0;
        put('h1fc,'h2019); finish_op(489);
        if(pixels[3864]!==0 || pixels[3865]!==255 || pixels[3879]!==255 || pixels[3880]!==0)
            $fatal(1,"SPX fractional edge carry");
        put('h1ec,'h84880008);
        rect(100,0,104,2); put('h1fc,'h2099); finish_op(494);
        if(pixels[100]!==255 || pixels[101]!==255 || pixels[1382]!==255 ||
           pixels[1383]!==255 || pixels[2664]!==255)
            $fatal(1,"SPX line");
        put('h270,'h20102000);
        rect(104,2,100,0); put('h1fc,'h2099); finish_op(499);
        if(pixels[100]!==0 || pixels[101]!==0 || pixels[1382]!==0 ||
           pixels[1383]!==0 || pixels[2664]!==0)
            $fatal(1,"SPX reverse line");
        put('h268,0); put('h270,3); put('h1ec,'h848f4208); put('h260,'h2a); put('h1e8,'h05000500);
        rect(20,1,20,2); put('h1fc,'h23ae); finish_op(501);
        put('h1ec,'h848b4248); put('h1e4,1300); put('h270,3);
        rect(22,1,22,2); put('h1fc,'h23cb); finish_op(503);
        if(pixels[1302]!==8'h2a || pixels[2582]!==8'h2a)
            $fatal(1,"SPX console endpoints");
        // Drawing the VMS block cursor twice restores the character.
        put('h1ec,'h848f4208); put('h260,'hff); put('h270,'h20102006);
        put('h1fc,'h23ae); finish_op(505);
        if(pixels[1302]!==8'hd5) $fatal(1,"SPX cursor invert");
        put('h1fc,'h23ae); finish_op(507);
        if(pixels[1302]!==8'h2a) $fatal(1,"SPX cursor restore");
        $display("PASS SPX fill, reverse overlapping copy, font expansion and stalls");
        $finish;
    end
endmodule
