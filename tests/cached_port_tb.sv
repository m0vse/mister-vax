module cached_port_tb;
    reg clk=0, reset=1, clear_cache=1, cache_disabled=0, cache_write_only=0;
    reg request=0, writing=0, cmi_ready=0;
    reg [23:0] address='h140, clear_address='h140;
    reg [31:0] write_data='habcd, cmi_read_data='h1234;
    wire ready, parity_fault, cmi_request, cmi_write;
    wire [23:0] cmi_address;
    wire [31:0] read_data, cmi_write_data;
    ka750_cached_port port(.*);
    task tick;
        begin #1 clk=1; #1 clk=0; #1; end
    endtask
    task check(input reg ack, bus, fault);
        begin
            #1;
            if ({ready,cmi_request,parity_fault} !== {ack,bus,fault})
                $fatal(1,"ready %b bus %b parity %b",ready,cmi_request,parity_fault);
            if (bus && (cmi_address !== address || cmi_write !== writing ||
                (writing && cmi_write_data !== write_data))) $fatal(1,"CMI payload");
        end
    endtask
    task hit(input [31:0] expected);
        begin
            check(0,0,0); tick(); check(1,0,0);
            if (read_data !== expected) $fatal(1,"hit %h expected %h",read_data,expected);
            tick();
        end
    endtask
    initial begin
        tick(); reset=0; clear_cache=0; request=1;
        check(0,0,0); tick();
        repeat(4) begin check(0,1,0); tick(); end
        cmi_ready=1; check(1,1,0); tick();
        cmi_ready=0; cmi_read_data='h5678; hit('h1234);
        writing=1; check(0,1,0); tick();
        cmi_ready=1; check(1,1,0); tick();
        writing=0; cmi_ready=0; hit('habcd);
        writing=1; cache_write_only=1; write_data='hdeadbeef;
        check(1,0,0); tick(); writing=0; cache_write_only=0; hit('hdeadbeef);
        cache_disabled=1; check(0,1,0); cmi_ready=1; check(1,1,0);
        if (read_data !== 'h5678) $fatal(1,"disabled cache returned stale data");
        tick(); cache_disabled=0; cmi_ready=0; hit('h5678);
        port.cache.lines[80][3]=~port.cache.lines[80][3];
        tick(); check(0,0,1);
        request=0; tick(); check(0,0,0);
        $display("PASS cache miss hold, write-through, local save, disabled hits and parity");
        $finish;
    end
endmodule
