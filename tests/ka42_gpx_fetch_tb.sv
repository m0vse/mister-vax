`timescale 1ns/1ps
module ka42_gpx_fetch_tb;
    reg clk=0,pixel=0,reset=1,start=0,bank=0,display_bank=0;
    reg grant=0,busy=0,valid=0;
    reg [63:0] data;
    reg [9:0] column;
    wire request,rd,done,burst_done;
    wire [7:0] burstcount,colour;
    wire [28:0] addr;
    wire [28:7] line_base={21'h12345,bank};
    ka42_gpx_fetch dut(.*);
    always #3 clk=!clk;
    always #1 pixel=!pixel;

    function automatic [7:0] pattern(input integer x,input bit b);
        pattern=8'(x*73+(x>>6)) ^ (b ? 8'hcf : 8'h15);
    endfunction
    function automatic [63:0] planes(input integer w,input bit b);
        integer i,p;
        reg [7:0] index;
        for (i=0;i<16;i=i+1) begin
            index=pattern((w/2)*16+i,b);
            for (p=0;p<4;p=p+1) planes[p*16+i]=index[4*(w%2)+p];
        end
    endfunction
    task automatic check_line(input bit b);
        display_bank=b;
        for (integer x=0;x<1024;x=x+1) begin
            column=x[9:0];
            @(posedge pixel); @(negedge pixel);
            if (colour!==pattern(x,b)) $fatal(1,"bank %b column %d data %h",b,x,colour);
        end
    endtask
    task automatic fetch(input bit b,input integer latency,input bit on_time);
        integer elapsed;
        bank=b; start=1;
        @(negedge clk); start=0; elapsed=0;
        for (integer k=0;k<8;k=k+1) begin
            // Give other clients eight clocks and stall the read for two.
            repeat (8) begin
                #1; if (!request || rd) $fatal(1,"grant");
                @(negedge clk); elapsed++;
            end
            grant=1;
            for (integer stall=0;stall<3;stall++) begin
                busy=stall<2;
                #1;
                if (!rd || addr!=={line_base,k[2:0],4'b0} || burstcount!=16)
                    $fatal(1,"burst %d address %h",k,addr);
                @(negedge clk); elapsed++;
            end
            repeat (latency) begin
                if (rd) $fatal(1,"duplicate request");
                @(negedge clk); elapsed++;
            end
            for (integer j=0;j<16;j=j+1) begin
                valid=1; data=planes(16*k+j,b);
                @(negedge clk); elapsed++;
            end
            valid=0; grant=0;
        end
        if (!done || request || (elapsed<=364)!=on_time) $fatal(1,"deadline %d",elapsed);
        $display("GPX row in %0d clocks with %0d wait clocks after each read command",elapsed,latency);
    endtask
    initial begin
        repeat (3) @(negedge clk); reset=0;
        fetch(0,8,1);
        fork
            fetch(1,16,1);
            check_line(0);
        join
        check_line(1);
        @(negedge clk);
        fetch(0,20,0);
        check_line(0);
        $display("PASS GPX dual line buffers, stalled bursts, planar pixels and deadline");
        $finish;
    end
endmodule
