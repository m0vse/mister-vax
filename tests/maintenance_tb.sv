// ECKAA scans 39-41. Exercise the bus separately from the 8085.
module maintenance_tb;
    reg clk=0, reset=1, write=0;
    reg [15:0] address=0;
    reg [7:0] data=0;
    wire [13:0] cs_bus,trap_address;
    reg [13:0] micro_address='h966;
    wire [31:0] wd;
    wire drive;
    reg [31:0] other=32'h01234567;
    wire [31:0] wbus=drive ? wd : other;
    wire [7:0] read_byte,clock_address,control_byte,status;
    ka750_maintenance dut(.*);
    task tick;
        begin #1 clk=1; #1 clk=0; #1; end
    endtask
    task store(input [15:0] a, input [7:0] b);
        begin address=a; data=b; write=1; tick(); write=0; end
    endtask
    task check(input [31:0] value);
        for(integer i=0;i<4;i=i+1) begin
            address=16'hf830+i; #1;
            if(read_byte!==value[8*i+:8]) $fatal(1,"WH %h byte %d",read_byte,i);
        end
    endtask
    initial begin
        tick(); reset=0;
        check(0);
        store('hf82c,'h78); store('hf82d,'h56); store('hf82e,'h34); store('hf82f,'h12);
        store('hf81d,'h15);
        if(wbus!==32'h12345678) $fatal(1,"WD order");
        store('hf81d,'h1d); store('hf81d,'h15); store('hf81d,'h05);
        if(drive!==0) $fatal(1,"WD still enabled");
        check('h12345678);
        store('hf81d,'h0d); check(other);
        other=32'h89abcdef; store('hf81d,'h0d); check('h01234567);
        store('hf81d,'h05); store('hf81d,'h0d); check(other);
        // Stream two DCS rows across the 6-bit wrap. WD drives WH on
        // the first M clock and the second row stops the clock.
        store('hf81d,5);
        store('hf801,63);
        store('hf800,'hcf);
        repeat(10) store('hf800,0);
        store('hf800,'hfb);
        repeat(10) store('hf800,'hff);
        store('hf801,63);
        if(control_byte!=='hcf) $fatal(1,"control byte alignment");
        store('hf802,0);
        tick();
        if(status[7] || clock_address!==63) $fatal(1,"first B clock");
        tick();
        if(clock_address!==0 || status[7]) $fatal(1,"wrap");
        tick();tick();
        if(clock_address!=='hc1 || !status[7]) $fatal(1,"STOP.CLOCK");
        check('h12345678);
        store('hf801,63);
        store('hf804,'hff);store('hf805,'h18);
        store('hf802,'hee);
        if(cs_bus!=='h18ff) $fatal(1,"inhibit");
        store('hf802,'hcc);tick();store('hf802,'hee);
        if(trap_address!==micro_address) $fatal(1,"early M clock");
        store('hf802,'hcc);tick();store('hf802,'hee);
        if(trap_address!=='h18ff) $fatal(1,"two ticks");
        store('hf804,0);store('hf802,'hac);tick();tick();
        if(trap_address!=='h1800 || !status[7]) $fatal(1,"single step");
        store('hf802,'h60);
        if(cs_bus!==micro_address) $fatal(1,"release");
        store('hf81e,'h40);store('hf81e,'h50);store('hf81e,'h40);
        if(status[7]) $fatal(1,"DC LOW clock");
        repeat(28) begin store('hf805,'h80);store('hf805,0);end
        if(status[0]!==1) $fatal(1,"VBUS DISABLE HI NEXT");
        repeat(11) begin store('hf805,'h80);store('hf805,0);end
        if(status[0]!==0) $fatal(1,"VBUS MSEQ INIT");
        reset=1; tick(); check(0);
        $display("PASS KC750 WD drive, WH edge capture and byte addressing");
        $finish;
    end
endmodule
