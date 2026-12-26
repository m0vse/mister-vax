module ubi_map_tb;
    reg clk=0, reset=1, request=0, writing=0, lookup=0;
    reg [31:0] address=0, write_data=0;
    reg [3:0] lanes=15;
    reg [17:0] ub_address=0;
    wire selected, ready, fault, response, valid, lookup_ready;
    wire [31:0] read_data;
    wire [1:0] path;
    wire [23:0] physical;
    ka750_ubi_map dut(.*);
    task tick;
        begin #1 clk=1; #1 clk=0; #1; end
    endtask
    task put(input integer index, input [31:0] value);
        begin
            address='hf30800+index*4; request=1; writing=1; write_data=value; #1;
            if(!selected || !ready || lookup_ready || fault!==(lanes!=15))
                $fatal(1,"write %h",address);
            tick(); request=0; writing=0;
        end
    endtask
    task translate(input [17:0] ub, input [23:0] pa, input [1:0] dp, input bit ok);
        begin
            lookup=1; ub_address=ub; #1;
            if(!lookup_ready) $fatal(1,"lookup busy");
            tick(); lookup=0;
            if(!response) tick();
            if(response!==1 || valid!==ok || (ok && (path!==dp || physical!==pa)))
                $fatal(1,"translation %h -> %h path %h valid %b",ub,physical,path,valid);
            tick();
            if(response || valid) $fatal(1,"repeated DMA response");
        end
    endtask
    integer i;
    initial begin
        tick(); reset=0;
        address='hf307fc; #1; if(selected) $fatal(1,"below MAP");
        address='hf31000; #1; if(selected) $fatal(1,"above MAP");
        address='h1f30800; #1; if(selected) $fatal(1,"high address alias");
        for(i=0;i<512;i=i+1) put(i,32'hff9f8000 | ((i&3)<<21) | (i*53));
        for(i=0;i<512;i=i+1) begin
            address='hf30800+4*i; request=1; #1;
            if(ready || fault) $fatal(1,"early read");
            tick();
            if(!ready || fault || read_data!==(32'h82000000 | ((i&3)<<21) | (i*53)))
                $fatal(1,"read MAP %d %h",i,read_data);
            request=0; tick();
            translate(i*512+23,i*53*512+24,i[1:0],1);
        end
        put(0,32'h82000009); put(1,32'h82000017);
        translate(511,23*512,0,1);
        // Start a crossing lookup, then queue a CPU read and another
        // DMA read. The crossing owns cycle two, then the CPU wins.
        lookup=1; ub_address=511; tick();
        address='hf30800; request=1; ub_address=512; #1;
        if(lookup_ready || response || ready) $fatal(1,"lost crossing priority");
        tick();
        if(!response || !valid || physical!==23*512 || ready || lookup_ready)
            $fatal(1,"crossing response during CPU request");
        tick();
        if(!ready || read_data!==32'h82000009 || lookup_ready || response)
            $fatal(1,"CPU read during lookup contention");
        tick(); request=0; #1;
        if(!lookup_ready) $fatal(1,"DMA blocked after CPU read");
        tick(); lookup=0;
        if(!response || !valid || physical!==23*512+1) $fatal(1,"lost queued DMA read");
        tick();
        put(1,32'h82200017);
        translate(511,0,0,0);
        put(2,0); translate(1024,0,0,0);
        put(511,32'h80007fff);
        lanes=3; put(511,0);
        translate('h3ffff,'hffffff,0,1);
        lookup=1; ub_address=511; tick(); lookup=0;
        reset=1; tick(); reset=0; tick();
        if(response || valid || ready) $fatal(1,"stale response");
        $display("PASS UI750 MAP 512 entries, PFN, paths, offset, wrap and invalid entries");
        $finish;
    end
endmodule
