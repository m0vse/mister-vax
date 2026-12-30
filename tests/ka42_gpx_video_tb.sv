`timescale 1ns/1ps
module ka42_gpx_video_tb;
    bit clk,pixel,reset,enable=1,valid;
    always #3 clk=!clk;
    always #1 pixel=!pixel;
    wire cpu_busy,cpu_valid,g_busy,g_valid,rd,wr,hs,vs,de,frame_toggle,underrun;
    wire [7:0] burstcount,be;
    wire [28:0] addr;
    wire [63:0] dout;
    wire [23:0] rgb;
    wire [8:0] g_index;
    reg [23:0] g_colour;
    always @(posedge pixel) g_colour<={15'd0,g_index};
    integer cycles=0,remaining=0,waits=0,reads=0,writes=0,points=0;
    reg [28:0] ptr;
    reg [63:0] data;
    bit g_rd,g_wr;
    wire busy=cycles%7==0;
    ka42_gpx_video dut(.*,.origin(11'd0),.command(16'd1),.cx(16'd216),.cy(16'd38),
        .sprite(512'd1),.cpu_rd(1'b1),.cpu_wr(1'b0),.cpu_addr(29'd123),
        .cpu_be(8'hff),.cpu_out(64'd0),.g_addr(18'd10000),.g_dout(64'd42));
    always @(posedge clk) begin
        cycles<=cycles+1;
        valid<=0;
        if(waits>0) waits<=waits-1;
        else if(remaining>0) begin
            valid<=1;
            remaining<=remaining-1;
            ptr<=ptr+1'b1;
            // Alternate pixels in plane zero and invert on odd rows.
            data<=ptr==123 ? 64'd123 : ptr[0] ? 0 : ptr[7] ? 64'h5555 : 64'haaaa;
        end
        if(rd && !busy) begin
            if(remaining!=0 || wr) $fatal(1,"overlapping reads");
            ptr<=addr;
            waits<=5;
            remaining<=burstcount;
            if (addr==123 ? burstcount!=1 :
                addr[28:18]!=11'h18a || burstcount!=(addr[17:0]==10000 ? 2 : 16))
                $fatal(1,"bad burst %h %d",addr,burstcount);
        end
        if(cpu_valid) begin
            if (data!==123) $fatal(1,"CPU response");
            reads<=reads+1;
            if (reads%4==0) g_rd<=1;
        end
        if(g_rd && !g_busy) g_rd<=0;
        if(g_valid && remaining==0) g_wr<=1;
        if(g_wr && !g_busy) begin
            if(!wr || dout!==42 || be!==255) $fatal(1,"GPU write");
            g_wr<=0; writes<=writes+1;
        end
        if(cycles>4000 || underrun) $fatal(1,"raster timeout");
    end
    always @(negedge pixel) if(de) begin
        if(rgb!==(points==0 ? 24'd257 : {23'b0,points[0]^points[10]}))
            $fatal(1,"pixel %d = %h",points,rgb);
        points=points+1;
        if(points==4096) begin
            if(reads<16 || writes<4) $fatal(1,"DDR starvation");
            $display("PASS GPX raster, cursor and shared DDR with %d reads and %d writes",reads,writes);
            $finish;
        end
    end
endmodule
