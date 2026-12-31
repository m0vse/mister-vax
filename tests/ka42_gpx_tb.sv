`timescale 1ns/1ps
module ka42_gpx_tb;
    reg clk=0,reset=1,valid=0,write=0,frame=0;
    reg [31:0] address=0,data=0;
    reg [1:0] size=1;
    wire ready,irq,fifo_irq;
    wire [31:0] q;
`ifdef KA42_GPX
    reg sys=0,commit=0,ack=0;
    reg [63:0] din,ram[0:262143];
    reg [17:0] second;
    reg pending=0;
    wire wait_gpu,rd,wr;
    wire [17:0] addr;
    wire [63:0] dout;
    wire [23:0] rgb;
    ka42_gpx dut(sys,commit,sys,1'b0,ack,din,9'd255,rgb,wait_gpu,rd,wr,
                 addr,dout,,,,,,3'd0,,clk,reset,valid,write,address,data,size,frame,ready,q,irq,fifo_irq);
    always @(posedge sys) begin
        ack<=rd || pending;
        pending<=rd;
        if(rd) begin din<=ram[addr]; second<=addr+1'b1; end
        if(pending) din<=ram[second];
        if(wr) ram[addr]<=dout;
    end
    task settle;
        integer timeout;
        begin
            #1; timeout=0;
            while(!reset && wait_gpu) begin
                #1 sys=1; #1 sys=0; #1;
                timeout=timeout+1;
                if(timeout>4096) $fatal(1,"GPX stall at %h",address);
            end
        end
    endtask
    task tick;
        begin
            settle(); commit=!reset; #1 sys=1; clk=1;
            #1 sys=0; clk=0; commit=0; #1;
        end
    endtask
`else
    ka42_gpx dut(clk,reset,valid,write,address,data,size,frame,ready,q,irq,fifo_irq);
    task tick;
        begin #1 clk=1; #1 clk=0; #1; end
    endtask
`endif
    task put(input [15:0] a,input [31:0] d);
        begin
            address={16'h3c00,a}; data=d; valid=1; write=1;
            tick(); valid=0; write=0;
        end
    endtask
    task check(input [15:0] a,input [31:0] d);
        begin
            address={16'h3c00,a}; valid=1; #1;
`ifdef KA42_GPX
            settle();
`endif
            if (!ready || q!==d) $fatal(1,"GPX %h expected %h got %h",a,d,q);
            tick(); valid=0;
        end
    endtask
    task viper(input [7:0] index,input [15:0] d);
        begin put(14,d); put(20,{8'h01,index}); end
    endtask
    initial begin
        tick(); reset=0;
        // The VMS workstation driver waits for AC then ITR before
        // loading a Viper register. A pending ID word can coexist with ITR.
        check(6,'hdc);
        put(14,'h1234);
        check(6,'hfc);
        put(14,'h5678);
        check(14,'h5678);
        check(6,'hdc);
        put('h300,255); put('h302,12); put('h302,34); put('h302,56);
`ifdef KA42_GPX
        tick();
        if(rgb!==24'h0c2238) $fatal(1,"palette %h",rgb);
`endif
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
        // Move a pair of groups up one row, including the erase strip.
        // Plane 0 scrolls. The other planes retain their old contents.
        viper('h60,1); viper('h82,'h20); viper('h8b,0);
        put('h48,0); put('h4a,1); put('h4c,32); put('h52,1);
        put(20,'h7c0); put(14,'h1234); put(14,'h5678);
        put('h1c,0); put('h1e,32); put('h20,0); put('h22,2);
        put('h28,1); frame=1; tick(); frame=0;
        put('h44,0); put('h46,0); put(20,'hbc4); tick(); check(14,'h1234);
        put('h44,16); put(20,'hbc4); tick(); check(14,'h5678);
        put('h46,1); put(20,'hbc4); tick(); check(14,0);
        // Change the Y offset as the ROM does when entering console mode.
        put('h26,1); check('h26,1); put('h46,0);
        put(20,'hbc4); tick(); check(14,0);
        put('h26,0); check('h26,0);
        put(20,'hbc4); tick(); check(14,'h5678);
        // V1.3 sets the exclusive right edge to 0x451 (85 * 13).
        // Check the last physical group after a line feed.
        put('h48,1008); put('h4c,16); put(20,'h7c0); put(14,'hb1ce);
        put('h1e,'h451); put('h28,1); frame=1; tick(); frame=0;
        put('h44,1008); put(20,'hbc4); tick(); check(14,'hb1ce);
        put('h46,1); put(20,'hbc4); tick(); check(14,0);
        put('h46,0);
        viper('h60,2); put('h4a,0); put('h4c,16);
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
        // An indexed blit crosses source and destination word boundaries
        // at different pixels. The frame pulse must not change its origin.
        viper('h60,1); viper('h90,4); viper('h91,4);
        put('h48,0); put('h4a,10); put('h4c,32); put('h52,1);
        put(20,'h7c0); put(14,'ha55a); put(14,'h1234);
        put('h48,96); put('h4a,11); put('h4c,64);
        put(20,'h7c0); repeat(4) put(14,0);
        put('h48,160); put('h4a,16);
        put(20,'h7c0); repeat(4) put(14,0);
        put('h2e,96); put('h30,11); put('h48,5); put('h4a,0);
        put('h44,8); put('h46,10); put('h4c,16); put(18,'hc0);
        put(20,'hec0); frame=1; tick(); frame=0; repeat(3) tick();
        put(18,'h80); put('h44,101); put('h46,11);
        put(20,'hbc4); tick(); check(14,'h34a5);
        // A reverse copy starts at the last pixel, including that pixel.
        put('h44,23); put('h46,10); put('h48,140); put('h4a,11);
        put('h4c,'h3ff0); put('h52,'h3fff);
        put(20,'hec0); repeat(4) tick();
        if (dut.drawing) $fatal(1,"reverse blit did not finish");
        put('h44,125); put('h46,11);
        put(20,'hbc4); tick(); check(14,'h34a5);
        // Four repeats of a 16-pixel source 2 tile on a FIFO display list.
        // The next list word must wait for all four groups to finish.
        put('h58,0); put('h5a,10); put('h5c,'h22);
        put('h48,160); put('h4a,16); put('h4c,64); put('h52,1);
        put('h8000,'h800a); put('h8002,'h16c0);
        put('h8004,'h800a); put('h8006,0);
        put('h202,0); put('h200,'h200);
        size=2; put('h20c,0); size=1; put('h20c,4);
        put('h202,'h40);
        if (fifo_irq) $fatal(1,"stale FIFO empty interrupt");
        repeat(7) begin
            tick();
            if (fifo_irq) $fatal(1,"interrupt before last list word");
        end
        tick(); if (!fifo_irq) $fatal(1,"missing list completion interrupt");
        put('h202,0); put('h200,0);
        put('h44,208); put('h46,16);
        put(20,'hbc4); tick(); check(14,'ha55a);
        // FileView restore on GPX. The driver sends 256 byte pixels
        // to an off-screen tile, two per queue word. The pixel event
        // must be independent of the threshold and survive a late enable.
        put('h202,'h81); put(2,'h40);
        put('h48,'he0); put('h4a,'h7e0); put('h4c,16); put('h52,16);
        for(integer n=0;n<128;n++) put('h8000+n*2,n);
        put('h20e,0); put('h20c,128); put(20,'h7a4); put('h200,'h4700);
        repeat(255) tick();
        check('h202,'h80);
        tick(); check('h206,0); check('h202,'h81);
        put('h202,2);
        if (!fifo_irq) $fatal(1,"missing pixel completion");
        tick(); if (fifo_irq) $fatal(1,"repeated pixel completion");
        // GAA writes both FCC CSRs in one MOVL, not two MOVWs.
        // Repeat with completion still pending from the first transfer.
        put('h202,0); size=2; put('h20c,0); size=1;
        put(20,'h7a4); put('h20c,128);
        size=2; put('h200,'h00024700); size=1;
        if(fifo_irq) $fatal(1,"stale pixel IRQ on transfer start");
        check('h202,'h82);
        repeat(255) begin
            tick();
            if(fifo_irq) $fatal(1,"early GAA pixel IRQ");
        end
        tick(); if(!fifo_irq) $fatal(1,"lost GAA pixel IRQ");
        check('h202,'h83);
        size=2; check('h200,'h0083e700); put('h200,0); size=1;
        check('h202,1); put('h202,1); check('h202,0); put(2,0);
        // A packed read with an odd size needs an extra FIFO flush.
        // Check that the final word is visible before the interrupt.
        put(2,'h20); put('h40,3); put('h42,1);
        put('h44,'he0); put('h46,'h7e0);
        put('h202,'h82); put('h200,'h500); put(20,'hba4);
        for(integer n=0;n<24 && !fifo_irq;n++) tick();
        if(!fifo_irq) $fatal(1,"missing packed read completion");
        check('h206,2); check('h202,'h83);
        put('h202,'h81); put('h200,0); put(2,0);
        // Keep a glyph inside a half-open clip rectangle. Outside
        // lanes must retain their previous pixels on both backends.
        viper('h60,1);
        put('h48,32); put('h4a,30); put('h4c,16); put('h52,4);
        put(20,'h7c0); repeat(4) put(14,'h8001);
        put('h36,35); put('h38,44); put('h3a,31); put('h3c,33);
        put(20,'h7c0); repeat(4) put(14,'hffff);
        if(dut.loading) $fatal(1,"clipped rows stalled transfer");
        put('h40,16); put('h42,1); put('h44,32);
        for(integer row=30;row<=33;row++) begin
            put('h46,row); put(20,'hbc4); tick();
            check(14,(row==31 || row==32) ? 'h8ff9 : 'h8001);
        end
        put('h36,0); put('h38,1024); put('h3a,0); put('h3c,2048);
        // Copy a 16-pixel glyph in reverse. The source stays readable
        // outside the destination clip, even with an indexed origin.
        put('h48,64); put('h4a,31); put('h4c,16); put('h52,1);
        put(20,'h7c0); put(14,'hffff);
        put('h48,96); put(20,'h7c0); put(14,0);
        put('h36,99); put('h38,108); put('h3a,31); put('h3c,32);
        put('h2e,96); put('h30,31); put(18,'hc0);
        put('h44,79); put('h46,31); put('h48,15); put('h4a,0);
        put('h4c,'h3ff0); put('h52,'h3fff); put(20,'hec0); repeat(3) tick();
        put(18,'h80); put('h44,96); put(20,'hbc4); tick(); check(14,'hff8);
        // Coordinates above the top edge must not wrap to VRAM row 2047.
        put('h36,0); put('h38,1024); put('h3a,0); put('h3c,2048);
        put('h48,0); put('h4a,2047); put('h4c,16); put('h52,1);
        put(20,'h7c0); put(14,'h1234);
        put('h4a,'h3fff); put(20,'h7c0); put(14,'hffff);
        put('h44,0); put('h46,2047); put(20,'hbc4); tick(); check(14,'h1234);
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
