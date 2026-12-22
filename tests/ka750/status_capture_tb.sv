`timescale 1ns/1ps
module status_capture_tb;
    reg clk=0;
    reg [121:0] source=0,previous=0;
    wire [121:0] captured;
    integer i;
    mister_status_capture dut(.clk(clk),.asynchronous_data(source),.stable_data(captured));
    task tick;begin #2;clk=1;#2;clk=0;#2;end endtask
    initial begin
        tick;tick;
        if(captured!==0)$fatal(1,"Observer did not settle after two samples");
        for(i=0;i<122;i=i+1)begin
            source=122'b1<<i;tick;
            if(captured!==previous)$fatal(1,"Observer bypassed first stage bit=%0d",i);
            tick;
            if(captured!==source)$fatal(1,"Observer failed to capture bit=%0d",i);
            previous=source;
        end
        $display("PASS: status observer, all122 pins and two-register latency");
        $finish;
    end
    initial begin #2000;$fatal(1,"Status observer timeout");end
endmodule
