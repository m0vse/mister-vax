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
    wire prefetch, force_parity, caer_write;
    wire tx, valid, framing, overrun;
    wire [7:0] received;
    reg [199:0] transcript=0;
    integer received_count=0;
    ka750_receiver #(.BIT_CLOCKS(8)) monitor(.clk(clk), .reset(reset),
        .rx(tx), .take(valid), .valid(valid), .data(received), .framing(framing), .overrun(overrun));
    always @(posedge clk) begin
        if (reset) begin
            transcript <= 0;
            received_count <= 0;
        end else if (valid) begin
            transcript <= {transcript[191:0],received};
            received_count <= received_count+1;
        end
        if (!reset && (framing || overrun)) $fatal(1,"serial error");
    end
    wire [3:0] memory_lanes, caer;
    reg inject=1;
    wire [7:0] ir, osr;
    wire memory_request, memory_write, memory_ready, cmi_request, parity_fault;
    wire [31:0] memory_address, memory_write_data, memory_read_data;
    wire parity_error, present, commit, driven, io_init, console_write, tu58_write;
    ka750_engine #(.IMAGE("build/init.hex"),.BIT_CLOCKS(8)) cpu(.fp_absent(1'b0),
        .clk(clk), .reset(reset), .advance(advance), .external_enable(external_enable),
        .external_address(external_address), .boot_device(2'b11), .panel_action(2'b11), .panel_halt(1'b0),
        .panel_locked(1'b0), .aclo(aclo), .tx(tx), .rx_valid(1'b0), .rx_data(8'b0),
        .memory_nxm(1'b0), .memory_fault(parity_fault), .caer(caer), .caer_write(caer_write),
        .force_parity(force_parity), .memory_lanes(memory_lanes),
        .br_level(2'd1), .br5_vector(10'b0), .br5_grant(),
        .memscr(32'b0), .tu58_data(32'h00800000), .ird_count(),
        .prefetch(prefetch), .ir(ir), .osr(osr), .memory_request(memory_request), .memory_write(memory_write),
        .memory_address(memory_address), .memory_write_data(memory_write_data),
        .memory_read_data(memory_read_data), .memory_ready(memory_ready),
        .cache_disabled(cache_disabled), .cache_write_only(cache_write_only),
        .clear_cache(clear_cache), .va(va), .memscar(memscar),
        .address(address), .word(word), .depth(depth), .commit(commit), .driven(driven),
        .step_count(step_count), .wbus(wbus), .d(d), .long_literal(long_literal), .pc(pc),
        .io_init(io_init), .present(present), .parity_error(parity_error),
        .crar(crar), .trar(trar), .console_write(console_write), .tu58_write(tu58_write));

    ka750_cached_port bridge(.prefetch(1'b0), .external_master(1'b0), .force_parity(force_parity && inject), .lanes(memory_lanes), .caer(caer),
        .caer_write(caer_write), .caer_in(wbus[27:24]), .clk(clk), .reset(reset), .clear_cache(clear_cache),
        .clear_address(va[23:0]), .cache_disabled(cache_disabled),
        .cache_write_only(cache_write_only), .request(memory_request), .writing(memory_write),
        .address(memory_address[23:0]), .write_data(memory_write_data),
        .ready(memory_ready), .read_data(memory_read_data), .parity_fault(parity_fault),
        .cmi_request(cmi_request), .cmi_ready(1'b1), .cmi_read_data(32'ha5a5a5a5));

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
    // UVERFY.MIC MV.SP.ZERO and MV.SP.CHECK.*. The first eight
    // locations are dual port and are only exercised once in the fill.
    task scratch_test(input integer fault_index, input integer fault_bit,
                      input integer expected_code);
        integer cycles, n, bitno, index, k;
        reg [31:0] expected;
        begin
            if (fault_index >= 0) begin
                reset=1; tick(); reset=0;
                external_enable=1; external_address='h166d; tick(); external_enable=0;
            end
            cycles=0; n=0; bitno=0;
            while (address !== 'h15df && address !== 'h3ef && cycles<4500) begin
                if (present !== 1 || parity_error !== 0 || cmi_request !== 0)
                    $fatal(1,"scratch fetch %h",address);
                if ($test$plusargs("scratch"))
                    $display("%h %h %h %h %h %h %h",address,wbus,d,cpu.flow.q,step_count,cpu.r_index,cpu.m_index);
                if (address == 'h17a8 && long_literal !== 32'h11111111)
                    $fatal(1,"scratch constant %h",long_literal);
                if (address == 'h1617) begin
                    for (k=0;k<56;k=k+1)
                        if (cpu.scratch[k] !== 0) $fatal(1,"uncleared slot %d",k);
                    if (fault_bit < 0 && fault_index >= 0) cpu.scratch[fault_index][0]=1;
                end
                if (address == 'h16ba || address == 'h16c4 ||
                    address == 'h16ca || address == 'h16d4) begin
                    index=n<8 ? n : n<48 ? n+8 : n-40;
                    expected=32'hffffffff >> (31-bitno);
                    if (n>=56 || cpu.scratch[index] !== expected || cpu.flow.q !== expected ||
                        (n<48 ? cpu.r_index : cpu.m_index) !== index)
                        $fatal(1,"slot %d bit %d Q %h stored %h",index,bitno,cpu.flow.q,cpu.scratch[index]);
                    if (fault_index==index && fault_bit==bitno) cpu.scratch[index][bitno]=0;
                    bitno=bitno+1;
                    if (bitno==32) begin n=n+1; bitno=0; end
                end
                tick(); cycles=cycles+1;
            end
            if (fault_index<0) begin
                if (address !== 'h15df || n!=56 || bitno!=0)
                    $fatal(1,"scratch exit %h PC %h at %d/%d",address,pc,n,bitno);
                for (k=0;k<56;k=k+1)
                    if (cpu.scratch[k] !== 'hffffffff) $fatal(1,"incomplete slot %d",k);
            end else if (address !== 'h3ef || pc !== expected_code)
                $fatal(1,"scratch fault %d exit %h PC %h",fault_index,address,pc);
        end
    endtask
    task explicit_test;
        integer cycles, k, index, comparisons;
        begin
            cycles=0; comparisons=0;
            while (address !== 'h1707 && cycles<200) begin
                if (present !== 1 || parity_error !== 0 || cmi_request !== 0)
                    $fatal(1,"address fetch %h PC %h",address,pc);
                if ($test$plusargs("explicit"))
                    $display("%h %h %h %h %h %h",address,wbus,d,cpu.flow.q,cpu.r_index,cpu.m_index);
                if (address == 'h17af) begin
                    for (k=0;k<48;k=k+1) begin
                        index=k<8 ? k : k+8;
                        if (cpu.scratch[index] !== {8{k[3:0]}})
                            $fatal(1,"slot %d pattern %h",index,cpu.scratch[index]);
                    end
                    if (cpu.scratch[8] !== 'h88888888) $fatal(1,"M8 copy");
                end
                if (word[47:42] == 'h28 && (address == 'h17af || address >= 'h16db && address <= 'h1705)) begin
                    if (driven !== 1 || wbus !== 0) $fatal(1,"mismatch %h %h",address,wbus);
                    comparisons=comparisons+1;
                end
                tick(); cycles=cycles+1;
            end
            if (address !== 'h1707 || comparisons!=20) $fatal(1,"explicit exit %h %d",address,comparisons);
            $display("PASS 48 indexed patterns and 20 explicit comparisons");
        end
    endtask
    task restore_test(input reg corrupt);
        integer cycles, checks, reads, k;
        begin
            if (corrupt) begin
                reset=1; tick(); reset=0;
                external_enable=1; external_address='h1707; tick(); external_enable=0;
            end
            cycles=0; checks=0; reads=0;
            while (address !== 'h17b4 && address !== 'h3ef && cycles<200) begin
                if (present !== 1 || parity_error !== 0 || cmi_request !== 0 || parity_fault !== 0)
                    $fatal(1,"unexpected restore access %h",address);
                if (address == 'h1653 && corrupt) cpu.scratch[4][5]=1;
                if (address == 'h1655) begin
                    if (d !== 7-checks) $fatal(1,"dual-port address %h",d);
                    checks=checks+1;
                end
                if (memory_request) begin
                    if (memory_write !== 0 || memory_address !== 'h100+4*reads)
                        $fatal(1,"restore address %h",memory_address);
                    if (memory_ready) begin
                        if (memory_read_data !== 'h75400000+reads)
                            $fatal(1,"restore data %h",memory_read_data);
                        reads=reads+1;
                    end
                end
                tick(); cycles=cycles+1;
            end
            if (corrupt) begin
                if (address !== 'h3ef || pc !== 'hce || checks!=4 || reads!=0)
                    $fatal(1,"dual-port fault %h PC %h",address,pc);
            end else begin
                if (address !== 'h17b4 || reads!=16 || checks!=8 || va !== 'h140)
                    $fatal(1,"restore %h PC %h reads %d checks %d VA %h",address,pc,reads,checks,va);
                for (k=0;k<16;k=k+1)
                    if (cpu.scratch[24+k] !== 'h75400000+k) $fatal(1,"restore R%d",k);
            end
        end
    endtask
    // Only instruction prefetch may miss in this cache-only diagnostic.
    always @(posedge clk) if (!reset && cmi_request &&
            (!prefetch || memory_write || memory_address > 12))
        $fatal(1,"unexpected CMI access %h at %h",memory_address,address);
    task xb_test;
        integer cycles, n, lo, hi, writes, stalls;
        reg [63:0] pattern;
        begin
            cycles=0; n=0; lo=0; hi=0; writes=0; stalls=0;
            while (address !== 'h17bc && cycles<6000) begin
                if ($test$plusargs("xb"))
                    $display("%h pc=%h va=%h wb=%h stream=%h valid=%b commit=%b depth=%d",
                        address,pc,va,wbus,cpu.stream,cpu.xb.valid,commit,depth);
                if (present !== 1 || parity_error !== 0 || parity_fault !== 0)
                    $fatal(1,"XB fetch %h PC %h",address,pc);
                pattern=64'b1 << n;
                if (memory_request && !prefetch && memory_ready) begin
                    if (memory_write !== 1 || memory_address !== (writes%2)*4 ||
                        memory_write_data !== (writes%2 ? pattern[63:32] : pattern[31:0]))
                        $fatal(1,"XB pattern write %h %h",memory_address,memory_write_data);
                    writes=writes+1;
                end
                if (cpu.stream_op && !cpu.available) begin
                    if (commit !== 0) $fatal(1,"empty XB consumed");
                    stalls=stalls+1;
                end
                if (commit) case (address)
                    'h170f: begin
                        if (pc !== 0 || cpu.stream !== pattern[31:0] || wbus !== 0)
                            $fatal(1,"XB low bit %d",n);
                        lo=lo+1;
                    end
                    'h1711: begin
                        if (pc !== 4 || cpu.stream !== pattern[63:32] || wbus !== 0)
                            $fatal(1,"XB high bit %d",n);
                        hi=hi+1;
                    end
                    'h018f: begin
                        if (pc !== 2 || {osr,ir} !== pattern[15:0])
                            $fatal(1,"decode bit %d",n);
                        n=n+1;
                    end
                endcase
                tick(); cycles=cycles+1;
            end
            if (n!=64 || lo!=64 || hi!=64 || writes!=128 || !stalls || pc !== 0 || depth !== 1)
                $fatal(1,"XB n=%d low=%d high=%d writes=%d stalls=%d at %h",n,lo,hi,writes,stalls,address);
            $display("PASS 64 cache patterns through XB, IR and OSR with prefetch stalls");
        end
    endtask
    task size_test;
        integer cycles, reads;
        reg [2:0] length;
        reg [31:0] position;
        begin
            cycles=0; reads=0; position=0;
            while (address !== 'h171d && cycles<200) begin
                if ($test$plusargs("xb"))
                    $display("%h pc=%h va=%h wb=%h stream=%h valid=%b commit=%b",
                        address,pc,va,wbus,cpu.stream,cpu.xb.valid,commit);
                if (present !== 1 || parity_error !== 0 || parity_fault !== 0)
                    $fatal(1,"ISIZE fetch %h PC %h",address,pc);
                if (commit && cpu.stream_op && depth == 1) begin
                    length=reads==1 ? 2 : reads==2 ? 4 : 1;
                    if (pc !== position || cpu.bytes !== length)
                        $fatal(1,"ISIZE step %d PC %h size %d",reads,pc,cpu.bytes);
                    if (position==3 && cpu.stream !== 32'haaccf0aa)
                        $fatal(1,"unaligned longword %h",cpu.stream);
                    position=position+length;
                    reads=reads+1;
                end
                tick(); cycles=cycles+1;
            end
            if (address !== 'h171d || reads!=4 || pc !== 8 || va !== 0)
                $fatal(1,"ISIZE exit %h PC %h VA %h",address,pc,va);
            $display("PASS byte, word, unaligned longword and byte across XB boundary");
        end
    endtask
    task finish_reset;
        integer cycles, clears, returns, sent;
        reg [255:0] message;
        begin
            cycles=0; clears=0; returns=0; sent=0; message=0;
            while ((address !== 'h964 || sent<22) && cycles<20000) begin
                if (present !== 1 || parity_error !== 0 || parity_fault !== 0)
                    $fatal(1,"cleanup fetch %h line %d tx %h",address,clears,message);
                if (console_write && crar==0) begin
                    message={message[247:0],wbus[23:16]};
                    sent=sent+1;
                end
                if (clear_cache) clears=clears+1;
                if (address=='h81d) begin
                    if (depth !== 0 || cache_write_only || clears!=1024)
                        $fatal(1,"MV cleanup depth %d clears %d",depth,clears);
                    returns=returns+1;
                end
                tick(); cycles=cycles+1;
            end
            advance=0;
            repeat(88) tick();
            if (received_count !== 25 || transcript !== {24'h0d0a25,message[175:0]})
                $fatal(1,"cold start serial %d %h",received_count,transcript);
            advance=1;
            if (address !== 'h964 || returns!=1 || clears!=2048 || pc !== 0 ||
                message !== {8'h25,8'h0d,8'h0a,8'h0d,8'h0a,"00000000  16",8'h0d,8'h0a,">>>"})
                $fatal(1,"cold start failed");
            $display("PASS cold reset through MV, INIT and HALT to serial %%%% and 00000000  16 >>>");
        end
    endtask
    task sweep_test;
        integer cycles, clears, reads, writes, line_no, bit_no;
        reg [31:0] expected;
        begin
            cycles=0; clears=0; reads=0; writes=0;
            while (address !== 'h1736 && cycles<330000) begin
                if (parity_error !== 0 || present !== 1 || parity_fault !== 0 ||
                    cmi_request !== 0 || pc !== 3 || address == 'h3ef)
                    $fatal(1,"cache sweep %h PC %h VA %h step %d",address,pc,va,step_count);
                if (memory_request && memory_ready) begin
                    if (clears < 1024) begin
                        if (!memory_write || memory_address !== 4092-clears*4 || memory_write_data !== 0)
                            $fatal(1,"clear %d VA %h data %h",clears,memory_address,memory_write_data);
                        clears=clears+1;
                    end else begin
                        line_no=(memory_write ? writes : reads)/33;
                        bit_no=(memory_write ? writes : reads)%33;
                        expected=(32'd1 << (bit_no+memory_write))-1;
                        if (memory_address !== 4092-line_no*4 ||
                            (memory_write ? memory_write_data : memory_read_data) !== expected)
                            $fatal(1,"line %d bit %d at %h VA %h write %h read %h expected %h step %d",
                                line_no,bit_no,address,va,memory_write_data,memory_read_data,expected,step_count);
                        if (memory_write) writes=writes+1;
                        else reads=reads+1;
                    end
                end
                tick(); cycles=cycles+1;
            end
            if (address !== 'h1736 || clears!=1024 || writes!=33792 || reads!=33792 || step_count!==2)
                $fatal(1,"sweep exit %h clears %d writes %d reads %d",address,clears,writes,reads);
            $display("PASS cache sweep, 1024 clears and 33792 read/write pairs");
        end
    endtask
    task group_test;
        integer cycles, traps, reads;
        begin
            cycles=0; traps=0; reads=0;
            while(address !== 'h17fd && cycles<75) begin
                if (present !== 1 || parity_error !== 0 || cmi_request !== 0 ||
                    memory_request !== 0 || pc !== 3)
                    $fatal(1,"TB test %h PC %h memory %b",address,pc,memory_request);
                if (cpu.trap) begin
                    if (cpu.requests !== 256 || commit !== 0 ||
                        address !== (traps ? 'h1690 : 'h1680))
                        $fatal(1,"TB trap %h requests %h",address,cpu.requests);
                    traps=traps+1;
                end
                if (address == 'h17d4) begin
                    if (memscar !== (reads[0] ? 8 : 13) ||
                        wbus !== (reads[0] ? 'h04000000 : reads ? 'h0a000000 : 'h05000000))
                        $fatal(1,"TB read %d %h %h",reads,memscar,wbus);
                    reads=reads+1;
                end
                tick(); cycles=cycles+1;
            end
            if (address !== 'h17fd || traps!=2 || reads!=4 || cpu.mme !== 0 ||
                cpu.tb_error !== 0 || cpu.tbgpr !== 0 || depth !== 1)
                $fatal(1,"TB exit %h traps %d reads %d",address,traps,reads);
            $display("PASS TB parity traps for both groups, TBGPR 5/A, MCESR 4 and MME clear");
        end
    endtask
    task parity_test;
        integer cycles, faults, traps, vectors, reads;
        reg [13:0] saved_tag;
        reg [35:0] saved_line;
        begin
            saved_tag=bridge.cache.tags[0];
            saved_line=bridge.cache.lines[0];
            cycles=0; faults=0; traps=0; vectors=0; reads=0;
            while(address !== 'h172d && address !== 'h3ef && cycles<48) begin
                if (parity_error !== 0 || present !== 1 || cmi_request !== 0 || pc !== 3)
                    $fatal(1,"parity test at %h PC %h",address,pc);
                if (parity_fault) begin
                    if (address !== 'h17c8 || prefetch || memory_write)
                        $fatal(1,"wrong parity source");
                    faults=faults+1;
                end
                if (cpu.trap) begin
                    if (address !== 'h1674 || commit !== 0 || cpu.requests !== 16)
                        $fatal(1,"MDR trap at %h",address);
                    traps=traps+1;
                end
                if (address == 'h28) begin
                    if (depth !== 2 || cpu.control.stack[2] !== 'h1674)
                        $fatal(1,"wrong trap frame");
                    vectors=vectors+1;
                end
                if (address == 'h17d4) begin
                    if (cpu.nxm!==0 || memscar !== (reads ? 4 : 8) || wbus !== (reads ? 'h0d000000 : 'h08000000))
                        $fatal(1,"MEMSCR %h = %h",memscar,wbus);
                    reads=reads+1;
                end
                tick(); cycles=cycles+1;
            end
            if (address !== 'h172d || faults!=1 || traps!=1 || vectors!=1 || reads!=2 ||
                depth !== 1 || caer !== 0 || cpu.bus_error !== 0 || pc !== 3)
                $fatal(1,"parity exit %h PC %h",address,pc);
            group_test();
            if (parity_error !== 1 || cpu.trap !== 1 || commit !== 0 || cpu.requests !== 1)
                $fatal(1,"control store fault not inhibited");
            tick();
            if (address !== 'h20 || depth !== 2 || cpu.control.stack[2] !== 'h17fd)
                $fatal(1,"control store vector %h",address);
            cycles=0;
            while(address !== 'h1733 && cycles<8) begin
                if (parity_error !== 0 || pc !== 3 || memory_request !== 0)
                    $fatal(1,"CS parity handler %h",address);
                tick(); cycles=cycles+1;
            end
            if (address !== 'h1733 || depth !== 1 || cpu.scratch[11] !== 1 || pc !== 3)
                $fatal(1,"CS parity return %h",address);
            $display("PASS control store parity trap, ERRCOD 1 and return to 17FE");
            sweep_test();
            finish_reset();
            // Enter the cache-only setup before the separate negative test.
            external_enable=1; external_address='h162d; tick(); external_enable=0;
            cycles=0;
            while (address !== 'h1795 && cycles<600) begin tick(); cycles=cycles+1; end
            if (cache_write_only !== 1) $fatal(1,"local write setup");
            // Replay with the original healthy line and injection disabled.
            bridge.cache.tags[0]=saved_tag;
            bridge.cache.lines[0]=saved_line;
            inject=0; external_enable=1; external_address='h1727; tick(); external_enable=0;
            cycles=0;
            while(address !== 'h3ef && cycles<24) begin
                if (parity_fault !== 0 || cpu.trap !== 0) $fatal(1,"spurious machine check");
                tick(); cycles=cycles+1;
            end
            if (address !== 'h3ef || pc !== 'h181) $fatal(1,"missing parity failure %h %h",address,pc);
            inject=1;
            $display("PASS cache parity machine check, return, MCESR/CAER clear and missing fault exit");
        end
    endtask
    task operand_test;
        integer cycles, checks;
        begin
            cycles=0; checks=0;
            while (address !== 'h1727 && cycles<180) begin
                if ($test$plusargs("operand"))
                    $display("%h pc=%h va=%h wb=%h d=%h ir=%h osr=%h R=%h size=%h commit=%b",
                        address,pc,va,wbus,d,ir,osr,cpu.rnum,cpu.dsize,commit);
                if (present !== 1 || parity_error !== 0 || parity_fault !== 0)
                    $fatal(1,"operand fetch %h PC %h",address,pc);
                if (address == 'h16ef && commit) begin
                    if (ir !== 0 || osr !== (checks ? 8'h61 : 8'h50) ||
                        cpu.rnum !== checks || cpu.ird_count !== checks ||
                        cpu.size_known !== 1 || cpu.dsize !== checks ||
                        pc !== 2+checks || wbus !== (1 << checks))
                        $fatal(1,"DSIZE operand %d OSR %h RNUM %h size %h",checks,osr,cpu.rnum,cpu.dsize);
                    checks=checks+1;
                end
                tick(); cycles=cycles+1;
            end
            if (address !== 'h1727 || checks!=2 || va !== 0 || depth !== 1)
                $fatal(1,"operand exit %h PC %h checks %d",address,pc,checks);
            $display("PASS DSIZE HALT, register R0 byte and register deferred R1 word");
        end
    endtask
    initial begin
        // Defined cold state for speculative reads preceding the cache sweep.
        for (i=0;i<4;i=i+1) bridge.cache.tags[i]=14'h1000;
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
            if (parity_error !== 0 || present !== 1 || parity_fault !== 0)
                $fatal(1,"unexpected fetch or CMI access at %h",address);
            if (tu58_write && trar == 3 && wbus[23] !== 0) $fatal(1,"cold flag");
            if (console_write && crar == 0) begin
                output_bytes={output_bytes[15:0],wbus[23:16]};
                chars=chars+1;
            end
            if (memory_request && !prefetch) begin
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
        scratch_test(-1,-1,0);
        explicit_test();
        restore_test(0); xb_test(); size_test(); operand_test(); parity_test(); restore_test(1);
        $display("PASS eight dual-port aliases, cache restore R0..15 and dual-port fault");
        scratch_test(16,-1,'h51); scratch_test(24,-1,'h54);
        scratch_test(40,-1,'h58); scratch_test(8,-1,'h5d);
        scratch_test(7,12,'h52); scratch_test(39,31,'h57);
        scratch_test(55,0,'h5b); scratch_test(15,22,'h5e);
        $display("PASS 56 scratchpad locations, 1792 comparisons and eight fault exits");
        walk(0); walk(1); walk(2);
        $display("PASS isolated 32-bit walks and R8/M8 fault exits");
        $finish;
    end
endmodule
