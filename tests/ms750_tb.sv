// EK-MS750-TD-001 tables 3-3, 3-4, 3-6 and 3-7.
module ms750_tb;
    reg clk=0, reset=1, io_init=0, request=1, writing=0, ram_write_done=0;
    reg [24:0] installed_bytes='h200000;
    reg [31:0] address='hf20008, write_data='1;
    reg [3:0] lanes=15;
    wire selected;
    wire [31:0] read_data;
    ka750_ms750 dut(.*);
    task tick;
        begin #1 clk=1; #1 clk=0; #1; end
    endtask
    task check(input [31:0] addr,expected);
        begin
            address=addr; #1;
            if(selected!==1 || read_data!==expected)
                $fatal(1,"CSR %h got %h expected %h",addr,read_data,expected);
        end
    endtask
    initial begin
        tick(); reset=0;
        check('hf20008,'h1ffff);
        installed_bytes='h60000;
        check('hf20008,'h10007);
        installed_bytes='h200000;
        writing=1; tick(); writing=0;
        check('hf20008,'h1ffff);
        address=0; writing=1; ram_write_done=1; lanes=3; tick();
        check('hf20008,'h1ffff);
        address=0; lanes=15; tick(); ram_write_done=0; writing=0;
        check('hf20008,'hffff);
        check('hf20000,0); check('hf20004,0);
        writing=1; tick(); writing=0;
        check('hf20004,'h1efffe7f);
        write_data=0; lanes=8; writing=1; tick(); writing=0;
        check('hf20004,'hfffe7f);
        io_init=1; tick(); io_init=0;
        check('hf20004,0); check('hf20008,'hffff);
        address='hf2000c; #1; if(selected!==0) $fatal(1,"CSR3");
        address='hf20400; #1; if(selected!==0) $fatal(1,"ROM alias");
        address='hf20008; installed_bytes='he00000; #1;
        if(selected!==0) $fatal(1,"false L0011");
        $display("PASS MS750 CSR decode, slot map, first longword and CSR1 masks");
        $finish;
    end
endmodule
