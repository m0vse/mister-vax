// EK-MS750-TD-001 tables 3-3, 3-4, 3-6 and 3-7.
module ms750_tb;
    reg clk=0, reset=1, io_init=0, request=1, writing=0, ram_write_done=0;
    reg [24:0] installed_bytes='h200000;
    reg [31:0] address='hf20008, write_data='1;
    reg [3:0] lanes=15;
    reg array_read=0, array_write=0, array_merge=0;
    reg [23:0] array_address=0;
    reg [31:0] array_data=0;
    reg [6:0] array_checks=7'h3c;
    wire [31:0] checked_data;
    wire corrected_status, rds_status;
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
        check('hf20000,0);
        writing=1; tick(); writing=0;
        check('hf20000,'h1fffffff);
        write_data='haaaaaaaa; lanes=5; writing=1; tick(); writing=0;
        check('hf20000,'h1faaffaa);
        write_data='hffffffff; lanes=15;
        check('hf20004,0);
        writing=1; tick(); writing=0;
        check('hf20004,'hffffffff);
        write_data=0; lanes=8; writing=1; tick(); writing=0;
        check('hf20004,'hffffff);
        io_init=1; tick(); io_init=0;
        check('hf20004,0); check('hf20008,'hffff);
        // DEC MS750 TD, tables 3-3 and 3-4. A correctable bit
        // still gets repaired with CRD reporting disabled.
        array_address='h200; array_data=1; array_read=1; tick();
        if(checked_data!==0 || corrected_status!==0) $fatal(1,"silent correction");
        check('hf20000,0);
        array_read=0; address='hf20004; write_data='h10000000; writing=1; tick(); writing=0;
        array_read=1; tick(); check('hf20000,'h20000258);
        array_data=3; array_address='h400; tick();
        if(!rds_status || checked_data!==3) $fatal(1,"RDS");
        array_address='h600; tick(); check('hf20000,'he0000441);
        array_read=0; writing=1; write_data='he0000000; tick(); writing=0;
        check('hf20000,'h441);
        lanes=15; address='hf20004; writing=1; write_data='h0a000200; tick(); writing=0;
        array_address='h200; array_data=1; array_read=1; tick();
        if(checked_data!==1 || corrected_status || rds_status) $fatal(1,"ECC disable");
        check('hf20004,'h0a00023c);
        array_read=0; writing=1; write_data='h1c000264; tick(); writing=0;
        array_data=0; array_read=1; tick();
        if(checked_data!==1 || !corrected_status) $fatal(1,"check substitution");
        array_address='h400; tick();
        if(checked_data!==0 || corrected_status) $fatal(1,"page scope");
        array_read=0; io_init=1; tick(); io_init=0;
        address='hf2000c; #1; if(selected!==0) $fatal(1,"CSR3");
        address='hf20400; #1; if(selected!==0) $fatal(1,"ROM alias");
        // Decode each slot independently as DEC ECKAM does.
        for(integer mb=1;mb<=14;mb=mb+1) begin
            integer total;
            installed_bytes=mb<<20; address='hf20008; #1;
            if(mb>2 && mb%2!=0) begin
                if(selected) $fatal(1,"unconfigured size %d",mb);
            end else begin
                if(!selected || read_data[25:24]!=(mb<=2 ? 0 : mb<=8 ? 1 : 3))
                    $fatal(1,"controller ID at %d MB",mb);
                total=0;
                for(integer j=0;j<8;j=j+1) begin
                    case(read_data[j*2+:2])
                        1: total=total+4096;
                        2: total=total+1024;
                        3: total=total+256;
                        default: ;
                    endcase
                end
                if(total!=mb*1024) $fatal(1,"map %h reports %d KiB",read_data,total);
            end
        end
        check('hf20008,'h03000295);
        reset=1; tick(); reset=0;
        check('hf20008,'h03010295);
        $display("PASS MS750 CSR decode, slot map, first longword and CSR1 masks");
        $finish;
    end
endmodule
