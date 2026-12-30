`timescale 1ns/1ps
// Exercise the 3:1 raster/system clock ratio with a continuously busy CPU
// and delayed DDR reads. Start eight rows before the VRAM wrap boundary.
module ka42_scanout_tb;
    bit clk,pixel,reset=1,enable;
    bit [511:0] sprite;
    bit [63:0] data;
    bit valid;
    wire cpu_busy,cpu_valid,rd,wr,hs,vs,de,frame_toggle,underrun;
    wire [28:0] addr;
    wire [7:0] be;
    wire [23:0] rgb;
    integer cycle=0,delay=0,rows=0,words=0,cpu_returns=0;
    bit pending;
    wire busy=cycle%13==7 || cycle%13==8;
    wire cpu_rd=!pending && cycle%5==0;
    wire cpu_wr=!pending && !cpu_rd;
    ka42_mono screen(.clk(clk),.pixel(pixel),.reset(reset),.enable(enable),
        .origin(8'hff),.command(16'h4005),.cx(16'd216),.cy(16'd33),.sprite(sprite),
        .cpu_rd(cpu_rd),.cpu_wr(cpu_wr),.cpu_addr(29'h6000042),.cpu_be(8'h0f),
        .cpu_busy(cpu_busy),.cpu_valid(cpu_valid),.busy(busy),.valid(valid),.data(data),
        .rd(rd),.wr(wr),.addr(addr),.be(be),.hs(hs),.vs(vs),.de(de),.rgb(rgb),
        .frame_toggle(frame_toggle),.underrun(underrun));
    function automatic [63:0] pattern(input [14:0] index);
        pattern=64'h123456789abcdef1 ^ {4{1'b0,index}};
    endfunction
    always @(posedge clk) begin
        cycle<=cycle+1;
        valid<=delay==1;
        if(delay>0) delay<=delay-1;
        if (cpu_valid) begin
            if(!pending || data!==64'hdeadbeef) $fatal(1,"misrouted response");
            pending<=0; cpu_returns<=cpu_returns+1;
        end
        if(cpu_rd && !cpu_busy) pending<=1;
        if(wr && (addr!=29'h6000042 || be!=8'h0f)) $fatal(1,"write changed");
        if(rd && !busy) begin
            if(delay!=0 || valid) $fatal(1,"overlap");
            delay<=2+cycle%4;
            if(addr==29'h6000042) data<=64'hdeadbeef;
            else begin
                if(addr[28:15]!={7'h18,7'h40} || be!='1) $fatal(1,"VRAM burst %h",addr);
                data<=pattern(addr[14:0]); words<=words+1;
            end
        end
        if(underrun) $fatal(1,"scanout underrun");
    end
    integer pixels=0,active=0,hs_count=0,vs_count=0,phase=0;
    task dot;
        begin
            #1; pixel=1; if(phase==0) clk=1;
            #1; pixel=0; if(phase==1) clk=0;
            phase=(phase+1)%3;
        end
    endtask
    initial begin
        sprite[1]=1; sprite[256]=1;
        repeat(15) dot(); reset=0; enable=1;
        repeat(1120*893) dot();
        while(!vs) dot();
        while(vs) dot();
        for(integer n=0;n<1120*893;n++) begin
            reg [63:0] line;
            reg expected;
            dot();
            if(hs) hs_count++;
            if(vs) vs_count++;
            if(de) begin
                line=pattern({11'((rows+2040)%2048),4'(active/64)});
                expected=line[active%64];
                if(rows==0 && active==0) expected=0;
                if(rows==0 && active==1) expected=!expected;
                if(rgb!=={24{expected}}) $fatal(1,"pixel (%d,%d) = %h",active,rows,rgb);
                active++; pixels++;
            end else begin
                if(rgb!=0) $fatal(1,"unblanked");
                if(active!=0) begin
                    if(active!=1024) $fatal(1,"line length");
                    active=0; rows++;
                end
            end
        end
        if(pixels!=1024*864 || rows!=864 || hs_count!=32*893 || vs_count!=4*1120 ||
           words<864*16 || cpu_returns<1000) $fatal(1,"raster totals or CPU starvation");
        $display("PASS 1024 x 864 monochrome raster, VRAM wrap, cursor and stalled DDR");
        $finish;
    end
endmodule
