`timescale 1ns/1ps
module ka42_gpx_tb;
    reg clk=0,reset=1,valid=0,write=0,frame=0;
    reg [31:0] address=0,data=0;
    reg [1:0] size=1;
    wire ready,irq,fifo_irq;
    wire [31:0] q;
    ka42_gpx dut(clk,reset,valid,write,address,data,size,frame,ready,q,irq,fifo_irq);
    task tick;
        begin #1 clk=1; #1 clk=0; #1; end
    endtask
    task put(input [15:0] a,d);
        begin
            address={16'h3c00,a}; data=d; valid=1; write=1;
            tick(); valid=0; write=0;
        end
    endtask
    task check(input [15:0] a,d);
        begin
            address={16'h3c00,a}; valid=1; #1;
            if (!ready || q!=={16'd0,d}) $fatal(1,"GPX %h expected %h got %h",a,d,q);
            tick(); valid=0;
        end
    endtask
    task viper(input [7:0] index,input [15:0] d);
        begin put(14,d); put(20,{8'h01,index}); end
    endtask
    initial begin
        tick(); reset=0;
        put('h300,255); put('h302,12); put('h302,34); put('h302,56);
        check('h300,0); put('h300,255);
        check('h302,12); check('h302,34); check('h302,56);
        put('h8000,'habcd); put('h200,1); put('h8000,'h0123);
        put('h200,0); check('h8000,'habcd);
        put('h200,1); check('h8000,'h0123); put('h200,0);
        // Feed two adjacent words to plane 0, then read across the boundary.
        viper('h60,1);
        put('h48,0); put('h4a,0); put('h4c,32); put('h52,1);
        put(20,'h7c0); put(14,'ha55a); put(14,'h1234);
        put('h40,16); put('h42,1); put('h44,8); put('h46,0);
        put(20,'hbc4); tick(); check(14,'h34a5);
        // Broadcast plane 0 to plane 1 using the source copy function.
        viper('h90,'h31); viper('h60,2); viper('h90,1);
        viper('h60,3); viper('h88,'hffff); viper('h84,'hca);
        viper('h8e,0); viper('h8f,'hffff);
        put('h48,64); put('h4c,16); put(20,'h7c0); put(14,0);
        put(18,'h80); put('h44,0); put('h48,64); put('h4c,16);
        put(20,'hec0); tick();
        viper('h60,2); put('h44,64); put(20,'hbc4); tick(); check(14,'ha55a);
        // Template at word C040 writes one literal then returns to the queue.
        put('h200,3); put('h8080,'h9007); put('h8082,'hbed5); put('h8084,'h4000);
        put('h200,0); put('h8000,'h4040);
        put('h48,96); put(20,'h7c0); put('h20c,1); put('h200,'h200);
        repeat (6) tick();
        check('h206,0); put('h200,0);
        put('h44,96); put(20,'hbc4); tick(); check(14,'hbed5);
        // Wrap through the end of FIFO RAM and verify threshold interrupt.
        put('h20e,'hbfff); put('h20c,0); check('h206,1); check('h204,4);
        put('h20e,0); check('h204,'h80);
        size=2; put('h20c,0); size=1; put('h202,'h40);
        if (!fifo_irq) $fatal(1,"threshold interrupt");
        tick(); if (fifo_irq) $fatal(1,"repeated threshold interrupt");
        // Check the cursor comparator via the colour board's word lanes.
        put('h400,'h6002); frame=1; tick(); frame=0; check('h200,'h8040);
        put('h400,'h6000); check('h200,'h8000);
        put(6,0); put(4,'h2000); frame=1; tick(); frame=0;
        if (!irq) $fatal(1,"vertical interrupt");
        tick(); if (irq) $fatal(1,"repeated interrupt");
        $display("PASS GPX palette, FIFO banks, packed pixels, plane broadcast and IRQ");
        $finish;
    end
endmodule
