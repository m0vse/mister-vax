module power_tb;
    reg clk=0, reset=1, advance=1, external_enable=0, aclo=1;
    reg [13:0] external_address=0;
    wire [13:0] address;
    wire [79:0] word;
    wire [3:0] depth, memscar;
    wire [31:0] wbus, va, d, long_literal, pc;
    wire [4:0] step_count;
    wire [1:0] trar, crar;
    wire cache_disabled, cache_write_only, clear_cache;
    wire memory_request, memory_write, memory_ready, cmi_request, parity_fault;
    wire [31:0] memory_address, memory_write_data, memory_read_data;
    wire parity_error, present, commit, driven, io_init, console_write, tu58_write;
    ka750_engine #(.IMAGE("build/init.hex"),.BIT_CLOCKS(8)) cpu(
        .clk(clk), .reset(reset), .advance(advance), .external_enable(external_enable),
        .external_address(external_address), .panel_action(2'b11), .panel_halt(1'b0),
        .panel_locked(1'b0), .aclo(aclo), .rx_valid(1'b0), .rx_data(8'b0),
        .memscr(32'b0), .tu58_data(32'h00800000), .ird_address(11'b0), .ird_count(3'b0),
        .memory_request(memory_request), .memory_write(memory_write),
        .memory_address(memory_address), .memory_write_data(memory_write_data),
        .memory_read_data(memory_read_data), .memory_ready(memory_ready),
        .cache_disabled(cache_disabled), .cache_write_only(cache_write_only),
        .clear_cache(clear_cache), .va(va), .memscar(memscar),
        .address(address), .word(word), .depth(depth), .commit(commit), .driven(driven),
        .step_count(step_count), .wbus(wbus), .d(d), .long_literal(long_literal), .pc(pc),
        .io_init(io_init), .present(present), .parity_error(parity_error),
        .crar(crar), .trar(trar), .console_write(console_write), .tu58_write(tu58_write));

    ka750_cached_port bridge(.clk(clk), .reset(reset), .clear_cache(clear_cache),
        .clear_address(va[23:0]), .cache_disabled(cache_disabled),
        .cache_write_only(cache_write_only), .request(memory_request), .writing(memory_write),
        .address(memory_address[23:0]), .write_data(memory_write_data),
        .ready(memory_ready), .read_data(memory_read_data), .parity_fault(parity_fault),
        .cmi_request(cmi_request), .cmi_ready(1'b0), .cmi_read_data(32'b0));

    task tick;
        begin #1 clk=1; #1 clk=0; #1; end
    endtask
    integer i, saves=0, chars=0, first=0, second=0, limit=0;
    reg [23:0] output_bytes=0;
    // Isolate the bus sequence with a zero step counter as specified
    // by MV.BUS.TEST. A corrupted scratch bit must select its error exit.
    task walk(input integer fault);
        integer r, m, cycles;
        begin
            reset=1; tick(); reset=0;
            external_enable=1; external_address='h179c; tick(); external_enable=0;
            r=0; m=0; cycles=0;
            while (address !== 'h166d && address !== 'h3ef && cycles<500) begin
                if (present !== 1 || parity_error !== 0) $fatal(1,"fetch %h",address);
                if (address == 'h17a2) begin
                    if (d !== (32'b1 << r)) $fatal(1,"R walk %d %h",r,d);
                    r=r+1;
                end
                if (address == 'h17a7) begin
                    if (cpu.flow.q !== (32'b1 << m)) $fatal(1,"M walk %d %h",m,cpu.flow.q);
                    m=m+1;
                end
                if (address == 'h164d && fault==1 && r==14)
                    cpu.scratch[16][13]=0;
                if (address == 'h168d && fault==2 && m==14)
                    cpu.scratch[8][13]=0;
                tick(); cycles=cycles+1;
            end
            if (fault==0) begin
                if (address !== 'h166d || r!=32 || m!=32) $fatal(1,"walk %h %d %d",address,r,m);
            end else if (address !== 'h3ef || pc !== (fault==1 ? 1 : 'h33))
                $fatal(1,"error exit %d %h %h",fault,address,pc);
        end
    endtask
    initial begin
        tick(); reset=0;
        for(i=0;i<16;i=i+1) cpu.scratch[24+i]=32'h75400000+i;
        if (address !== 0) $fatal(1,"reset");
        tick();
        if (address !== 'h80f || io_init !== 1) $fatal(1,"initial IOINIT");
        tick();
        for(i=524288;i>0;i=i-1) begin
            if (address !== 'h800 || io_init !== 1 || wbus !== i-1)
                $fatal(1,"startup delay %h %h %d",address,wbus,i);
            tick();
        end
        repeat(3) begin
            if (address !== 'h801) $fatal(1,"ACLO test");
            tick();
            if (address !== 'h81b) $fatal(1,"ACLO ignored");
            tick();
        end
        aclo=0; #1;
        while (address !== 'h166d && limit < 5000) begin
            if (parity_error !== 0 || present !== 1 || cmi_request !== 0 || parity_fault !== 0)
                $fatal(1,"unexpected fetch or CMI access at %h",address);
            if (tu58_write && trar == 3 && wbus[23] !== 0) $fatal(1,"cold flag");
            if (console_write && crar == 0) begin
                output_bytes={output_bytes[15:0],wbus[23:16]};
                chars=chars+1;
            end
            if (memory_request) begin
                if (memory_write !== 1 || memory_ready !== 1 || !cache_write_only ||
                    memory_address !== 'h13c-saves*4 ||
                    memory_write_data !== 'h7540000f-saves)
                    $fatal(1,"cache save %d: %h %h",saves,memory_address,memory_write_data);
                saves=saves+1;
            end
            if (address == 'h17a2) first=first+1;
            if (address == 'h17a7) second=second+1;
            if ($test$plusargs("trace") && address >= 'h1600)
                $display("%h %h %h %h %h %h",address,wbus,d,cpu.flow.q,step_count,depth);
            tick(); limit=limit+1;
        end
        if (address !== 'h166d || chars != 3 || output_bytes !== 24'h0d0a25 ||
            saves != 16 || second != 32 || first < 1)
            $fatal(1,"MV %h tx %h saves %d loops %d %d",address,output_bytes,saves,first,second);
        for (i=0;i<16;i=i+1)
            if (bridge.cache.lines[64+i][31:0] !== 'h75400000+i) $fatal(1,"save %d",i);
        $display("PASS reset to MV scratchpad entry, saved 16 registers, R cycles %d M cycles %d",first,second);
        walk(0); walk(1); walk(2);
        $display("PASS isolated 32-bit walks and R8/M8 fault exits");
        $finish;
    end
endmodule
