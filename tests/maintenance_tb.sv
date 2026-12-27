// ECKAA scans 39-41. Exercise the bus separately from the 8085.
module maintenance_tb;
    reg clk=0, reset=1, write=0;
    reg [15:0] address=0;
    reg [7:0] data=0;
    wire [31:0] wd;
    wire drive;
    reg [31:0] other=32'h01234567;
    wire [31:0] wbus=drive ? wd : other;
    wire [7:0] read_byte;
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
        reset=1; tick(); check(0);
        $display("PASS KC750 WD drive, WH edge capture and byte addressing");
        $finish;
    end
endmodule
