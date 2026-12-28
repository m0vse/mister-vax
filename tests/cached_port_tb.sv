module cached_port_tb;
    reg [3:0] lanes=15;
    reg force_parity=0, caer_write=0;
    reg [3:0] caer_in=0;
    wire [3:0] caer;
    reg clk=0, reset=1, clear_cache=1, cache_disabled=0, cache_write_only=0;
    wire local_miss;
    reg prefetch=0;
    reg external_master=0;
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
        // An instruction-stream miss must not replace the last operand hit.
        prefetch=1; address='h148; check(0,0,0); tick(); check(0,1,0); tick();
        cmi_ready=1; tick(); cmi_ready=0; prefetch=0;
        if(caer[0]!==1) $fatal(1,"prefetch changed CAER");
        external_master=1; writing=1; cache_disabled=1; address='h1140;
        check(0,0,0); tick(); check(0,1,0); tick();
        cmi_ready=1; check(1,1,0); tick();
        external_master=0; writing=0; cache_disabled=0; address='h140; cmi_ready=0;
        hit('h1234);
        external_master=1; writing=1; cache_disabled=1;
        check(0,0,0); tick(); check(0,1,0); tick();
        cmi_ready=1; check(1,1,0); tick();
        external_master=0; writing=0; cache_disabled=0; cmi_ready=0;
        check(0,0,0); tick(); check(0,1,0);
        cmi_ready=1; tick(); cmi_ready=0; hit('h5678);
        writing=1; check(0,1,0); tick();
        cmi_ready=1; check(1,1,0); tick();
        writing=0; cmi_ready=0; hit('habcd);
        writing=1; cache_write_only=1; write_data='hdeadbeef;
        check(1,0,0); tick(); writing=0; cache_write_only=0; hit('hdeadbeef);
        cache_disabled=1; check(0,1,0); cmi_ready=1; check(1,1,0);
        if (read_data !== 'h5678) $fatal(1,"disabled cache returned stale data");
        tick(); cache_disabled=0; cmi_ready=0; hit('h5678);
        // ECKAC 01F. Two forced reads set DATA then LOST without
        // changing the stored line or its tag parity.
        force_parity=1;
        tick(); check(0,0,1); tick();
        if(caer!==5) $fatal(1,"forced read %h",caer);
        tick(); check(0,0,1); tick();
        if(caer!==7) $fatal(1,"second forced read %h",caer);
        request=0; force_parity=0; caer_write=1; tick(); caer_write=0;
        request=1; hit('h5678);
        port.cache.lines[80][3]=~port.cache.lines[80][3];
        tick(); check(0,0,1);
        tick(); request=0; tick(); check(0,0,0);
        if (caer !== 5) $fatal(1,"data fault %h",caer);
        caer_write=1; tick(); caer_write=0;
        if (caer !== 0) $fatal(1,"CAER clear");
        request=1; writing=1; cache_write_only=1; force_parity=1;
        check(1,0,0); tick(); writing=0; force_parity=0;
        tick(); check(0,0,1); tick();
        if (caer !== 4'hd) $fatal(1,"forced tag/data hit %h",caer);
        tick(); check(0,0,1); tick();
        if (caer !== 4'hf) $fatal(1,"second fault %h",caer);
        writing=1; tick(); writing=0; hit(write_data);
        if (caer !== 4'hf) $fatal(1,"repair lost error history");
        lanes=3; write_data=32'h12345678; writing=1;
        check(0,0,0); tick(); check(1,0,0); tick(); writing=0; hit(32'hdead5678);
        address[12]=1; writing=1; tick(); check(1,0,0); tick();
        address[12]=0; writing=0; hit(32'hdead5678);
        cache_write_only=0;
        // Partial CMI write to a conflicting line must leave the old tag
        // and all four data bytes untouched, even under backpressure.
        address[12]=1; writing=1; lanes=4'b0110; write_data='h00cdab00;
        check(0,0,0); tick(); check(0,1,0); tick();
        cmi_ready=1; check(1,1,0); tick();
        cmi_ready=0; writing=0; address[12]=0; hit(32'hdead5678);
        writing=1; check(0,0,0); tick(); cmi_ready=1; check(1,1,0); tick();
        writing=0; cmi_ready=0; hit(32'hdecdab78);
        $display("PASS partial write miss preserves conflicting line, hit merges selected bytes");
        address='h144; clear_address=address; cache_write_only=0;
        check(0,0,0); tick(); check(0,1,0); tick();
        clear_cache=1; check(0,1,0); tick();
        cmi_ready=1; check(1,1,0);
        if (read_data !== cmi_read_data) $fatal(1,"lost response during invalidate");
        tick(); clear_cache=0; cmi_ready=0;
        check(0,0,0); tick(); check(0,1,0);
        $display("PASS pending cache miss across invalidate without stale fill");
        $display("PASS cache miss hold, write-through, local save, disabled hits, forced parity and CAER");
        $finish;
    end
endmodule
