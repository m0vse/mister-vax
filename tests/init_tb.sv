module init_tb #(parameter CACHED=0);
    reg clk=0, reset=1, advance=0, external_enable=0;
    reg [13:0] external_address=0;
    reg [1:0] panel_action=3, boot_device=3;
    reg panel_halt=0, panel_locked=0, aclo=0;
    wire [3:0] memscar;
    wire cache_disabled, cache_write_only;
    wire [31:0] scbb, fpd_offset, pc;
    wire [13:0] address;
    wire [79:0] word;
    wire present, parity_error, driven;
    wire [31:0] long_literal, wbus;
    wire [4:0] ipl, software_level;
    wire [2:0] ast_level;
    wire interrupt_stack;
    wire [3:0] depth;
    wire processor_init, io_init, console_write, tu58_write;
    wire [1:0] crar, trar;
    wire commit, flag1, clear_tb, clear_cache;
    wire [31:0] va, d, tb_address;
    wire [4:0] step_count;
    wire rx_take, tx, tx_ready, tu58_read, memscr_write;
    reg [31:0] tu58_data=32'h00a50000;
    integer cold_writes=0;
    always @(posedge clk) if (tu58_write && trar == 3) begin
        if (wbus !== 32'h00250000) $fatal(1,"cold bit read-modify-write %h",wbus);
        tu58_data <= wbus;
        cold_writes <= cold_writes+1;
    end
    wire memory_request, memory_write, unsupported;
    wire memory_read_lock, memory_write_unlock;
    wire prefetch;
    wire [7:0] ir, osr;
    wire [31:0] memory_address, memory_write_data;
    // Model a delayed DDR3 slave. Exercise the same script with and without cache.
    reg [63:0] ram [0:262143];
    integer delay_count=0, transfers=0, instructions=0, inits=0;
    always @(posedge clk) begin
        if (processor_init) inits <= inits+1;
        if (commit && address == 'h310 && instructions==7 && wbus !== 'h041f0008)
            $fatal(1,"MOVL negative NZVC in saved PSL %h",wbus);
        if (commit && engine.but_code==1 && ir=='hd0 &&
            (engine.dsize !== 2 || engine.ird_count > 1 ||
             (engine.ird_count == 0 && !engine.available)))
            $fatal(1,"MOVL destination decode %h",pc);
        if (commit && engine.but_code == 4) begin
            case (instructions)
                0: check_fetch('h200,1);
                1: check_fetch('h201,0);
                2: check_fetch('h202,0);
                3: check_fetch('h204,'hd0);
                4: check_fetch('h207,'hd0);
                5: check_fetch('h20a,'hd0);
                6: check_fetch('h211,0);
                7: check_fetch('h214,'hd6);
                8: check_fetch('h216,'hd7);
                9: check_fetch('h218,0);
                10: check_fetch('h21c,'hd0);
                11,13,15: check_fetch('h21f,'hd7);
                12,14,16: check_fetch('h221,'h12);
                17: check_fetch('h223,'h11);
                18: check_fetch('h226,1);
                19: check_fetch('h227,0);
                20: check_fetch('h228,'hd0);
                21: check_fetch('h22b,'hd0);
                22: check_fetch('h22e,'hd0);
                23: check_fetch('h231,0);
                24: check_fetch('h234,'hd0);
                25: check_fetch('h237,'hd0);
                26: check_fetch('h23a,'hd0);
                27: check_fetch('h23e,'hd0);
                28: check_fetch('h244,'hd0);
                29: check_fetch('h24d,'hd0);
                30: check_fetch('h258,'hd0);
                31: check_fetch('h261,'hd0);
                32: check_fetch('h268,0);
                33: check_fetch('h26c,'hd0);
                34: check_fetch('h26f,'hd0);
                35: check_fetch('h273,'hd0);
                36: check_fetch('h277,'hd0);
                37: check_fetch('h27c,'hd0);
                38: check_fetch('h281,0);
                default: $fatal(1,"unexpected IRD1");
            endcase
            instructions <= instructions+1;
        end
    end
    wire memory_ready, memory_fault, rd, wr;
    wire [31:0] memory_read_data;
    wire [7:0] lanes, burst;
    wire [28:0] location;
    task check_access(input bit writing, input [31:0] location32);
        if (memory_write !== writing || memory_address !== location32)
            $fatal(1,"transfer %d expected %h got %h write %b",transfers,location32,memory_address,memory_write);
    endtask
    task check_fetch(input [31:0] expected_pc, input [7:0] opcode);
        if (pc !== expected_pc || engine.stream[7:0] !== opcode)
            $fatal(1,"IRD1 instruction %d PC %h stream %h",instructions,pc,engine.stream);
    endtask
    wire [63:0] payload;
    wire busy = delay_count < 3;
    wire response = delay_count == 6;
    wire [3:0] memory_lanes, caer;
    wire caer_write, force_parity;
    integer hits=0, reads=0, writes=0;
    generate if (CACHED) begin : cached
        ka750_main_memory main_ram(.prefetch(1'b0), .external_master(1'b0), .nxm(), .clk(clk), .reset(reset), .cpu_reset(1'b0),
            .lanes(memory_lanes), .caer(caer), .caer_write(caer_write), .caer_in(wbus[27:24]),
            .cache_disabled(cache_disabled), .cache_write_only(cache_write_only),
            .force_parity(force_parity), .clear_cache(clear_cache), .clear_address(va[23:0]),
            .base_page(8'h30), .installed_bytes(25'h200000),
            .request(memory_request), .writing(memory_write),
            .address(memory_address), .write_data(memory_write_data),
            .ready(memory_ready), .fault(memory_fault), .read_data(memory_read_data),
            .DDRAM_BUSY(busy), .DDRAM_ADDR(location), .DDRAM_BURSTCNT(burst),
            .DDRAM_DOUT(ram[location[17:0]]), .DDRAM_DOUT_READY(response),
            .DDRAM_RD(rd), .DDRAM_DIN(payload), .DDRAM_BE(lanes), .DDRAM_WE(wr));
    end else begin : direct
        assign caer=0;
        ka750_ddram main_ram(.lanes(memory_lanes), .clk(clk), .reset(reset), .cpu_reset(1'b0),
            .base_page(8'h30), .installed_bytes(25'h200000),
            .request(memory_request), .writing(memory_write),
            .address(memory_address), .write_data(memory_write_data),
            .ready(memory_ready), .fault(memory_fault), .read_data(memory_read_data),
            .DDRAM_BUSY(busy), .DDRAM_ADDR(location), .DDRAM_BURSTCNT(burst),
            .DDRAM_DOUT(ram[location[17:0]]), .DDRAM_DOUT_READY(response),
            .DDRAM_RD(rd), .DDRAM_DIN(payload), .DDRAM_BE(lanes), .DDRAM_WE(wr));
    end endgenerate
    always @(posedge clk) begin
        if (rd && !busy) reads <= reads+1;
        if (wr && !busy) writes <= writes+1;
        if (memory_request && !memory_write && memory_ready && !response) hits <= hits+1;
    end
    always @(posedge clk) begin
        if (memory_fault) $fatal(1,"DDR range %h",memory_address);
        if (rd || wr) begin
            if (!memory_request || location !== {8'h30,memory_address[23:3]} ||
                wr !== memory_write || burst !== 1 || delay_count>3)
                $fatal(1,"DDR command %h",location);
            if (wr && !busy) begin
                if (lanes !== (memory_address[2] ? 8'hf0 : 8'h0f))
                    $fatal(1,"DDR deposit lane %h at %h",lanes,location);
                if (memory_address[2]) ram[location[17:0]][63:32] <= payload[63:32];
                else ram[location[17:0]][31:0] <= payload[31:0];
            end
        end
        if (memory_request) begin
            if (prefetch) begin
                if (memory_write !== 0 || memory_address[1:0] !== 0) $fatal(1,"bad prefetch");
            end else begin
                if (transfers >= 20) begin
                    if (commit !== 0) $fatal(1,"early retirement");
                    case (transfers)
                        20,21,22,23,24,25,26,27,28,29,30,31,32,33:
                            check_access(1,'h234+4*(transfers-20));
                        34: check_access(0,'h400);
                        35: check_access(1,'h404);
                        36: check_access(0,'h404);
                        37: check_access(1,'h400);
                        38: check_access(1,'h408);
                        39: check_access(0,'h400);
                        40: check_access(1,'h40c);
                        41: check_access(0,'h408);
                        42: check_access(1,'h410);
                        43: check_access(0,'h40c);
                        44: check_access(1,'h414);
                        45: check_access(0,'h410);
                        46: check_access(1,'h418);
                        47: check_access(0,'h418);
                        48: check_access(1,'h420);
                        49: check_access(1,'h424);
                        50: check_access(1,'h26c);
                        51: check_access(1,'h270);
                        52: check_access(1,'h274);
                        53: check_access(1,'h278);
                        54: check_access(1,'h27c);
                        55: check_access(1,'h280);
                        56: check_access(0,'h420);
                        57: check_access(0,'h400);
                        58: check_access(0,'h424);
                        59: check_access(1,'h41c);
                        60: check_access(0,'h424);
                        61: check_access(0,'h41c);
                        62: check_access(0,'h424);
                        63: check_access(1,'h41c);
                        64: check_access(0,'h424);
                        65: check_access(0,'h41c);
                        66: check_access(0,'h424);
                        67: check_access(1,'h41c);
                        default: $fatal(1,"unexpected data cycle");
                    endcase
                end else if (transfers >= 15) begin
                    if (transfers > 19 || commit !== 0 ||
                        memory_write !== (transfers==15 || transfers==17) ||
                        memory_address !== (transfers<17 ? 32'h400 : 32'h404) ||
                        (memory_write && memory_write_data !== 32'h1234abcd))
                        $fatal(1,"data cycle %d address %h data %h",transfers,memory_address,memory_write_data);
                end else if (commit !== 0 || memory_write !== (transfers!=1) ||
                    memory_address !== (transfers>=2 ? 32'h200+4*(transfers-2) : 32'h001ffffc) ||
                    (transfers==0 && memory_write_data !== 32'hdeadbeef))
                    $fatal(1,"bad transfer %h data %h",memory_address,memory_write_data);
                if (memory_ready) transfers <= transfers+1;
            end
            delay_count <= memory_ready ? 0 : delay_count+1;
            if (delay_count>6) $fatal(1,"missing DDR response");
        end else if (delay_count != 0) $fatal(1,"request withdrawn");
    end
    localparam BIT_CLOCKS=8;
    reg rx=1;
    wire rx_valid, framing, overrun;
    wire [7:0] rx_data;
    ka750_receiver #(.BIT_CLOCKS(BIT_CLOCKS)) receiver(.take(rx_take),
        .data(rx_data), .valid(rx_valid), .*);
    ka750_engine #(.BIT_CLOCKS(BIT_CLOCKS), .IMAGE("build/init.hex")) engine(.rdm_vector(1'b0),.rdm_data(32'b0),.wd_drive(1'b0),.wd(32'b0),.fp_absent(1'b0),
        .br_level(2'd1), .br5_vector(10'b0), .br5_grant(),
        .memscr(32'b0),
        .patch_lookup(), .patch_redirect(1'b0), .patch_slices(80'b0),
        .toy_seed(1'b0), .toy_base(32'b0),
        .peer_lock_request(1'b0), .peer_unlock(1'b0), .peer_lock_granted(),
        .memory_corrected(1'b0), .memory_nxm(memory_fault), .pme(), .ird_count(), .dispatching(), .*);

    reg seed=0, probe=0;
    reg [31:0] test_address=0;
    wire hit, cache_fault, cache_ready;
    wire [3:0] byte_fault;
    wire [31:0] cache_data;
    ka750_cache cache(.clk(clk), .force_parity(1'b0), .lookup(probe), .fill(seed), .invalidate(clear_cache),
        .address(clear_cache ? va[23:0] : test_address[23:0]), .data_in(test_address),
        .ready(cache_ready), .hit(hit), .tag_fault(cache_fault),
        .data_fault(byte_fault), .data_out(cache_data));
    // Sample the pin at the middle of each serial bit, independent
    // of the transmitter state, WBUS and internal write strobes.
    localparam EXPECTED = {8'h0d,8'h0a,"00000000  16",8'h0d,8'h0a,">>>H",8'h0d,8'h0a,
        ">>>E/G 5",8'h0d,8'h0a,"      G      00000005      00000000",8'h0d,8'h0a,
        ">>>D/G 5 1234ABCD",8'h0d,8'h0a,">>>E/G 5",8'h0d,8'h0a,
        "      G      00000005      1234ABCD",8'h0d,8'h0a,">>>D/P 1FFFFC DEADBEEF",8'h0d,8'h0a,">>>E/P 1FFFFC",8'h0d,8'h0a,
        "      P      001FFFFC      DEADBEEF",8'h0d,8'h0a,">>>D/P 200 1",8'h0d,8'h0a,
        ">>>S 200",8'h0d,8'h0a,8'h0d,8'h0a,"00000202  06",8'h0d,8'h0a,
        ">>>C",8'h0d,8'h0a,8'h0d,8'h0a,"00000203  06",8'h0d,8'h0a,
        ">>>D/P 204 D05655D0",8'h0d,8'h0a,">>>D/P 208 8FD0572A",8'h0d,8'h0a,
        ">>>D/P 20C 9234ABCD",8'h0d,8'h0a,">>>D/P 210 58",8'h0d,8'h0a,
        ">>>S 204",8'h0d,8'h0a,8'h0d,8'h0a,"00000212  06",8'h0d,8'h0a,
        ">>>E/G 8",8'h0d,8'h0a,"      G      00000008      9234ABCD",8'h0d,8'h0a,
        ">>>D/P 214 57D756D6",8'h0d,8'h0a,">>>D/P 218 0",8'h0d,8'h0a,
        ">>>S 214",8'h0d,8'h0a,8'h0d,8'h0a,"00000219  06",8'h0d,8'h0a,
        ">>>D/P 21C D75903D0",8'h0d,8'h0a,">>>D/P 220 11FC1259",8'h0d,8'h0a,
        ">>>D/P 224 10001",8'h0d,8'h0a,">>>S 21C",8'h0d,8'h0a,8'h0d,8'h0a,
        "00000228  06",8'h0d,8'h0a,
        ">>>D/G 1 400",8'h0d,8'h0a,">>>D/G 2 404",8'h0d,8'h0a,
        ">>>D/P 228 D06155D0",8'h0d,8'h0a,">>>D/P 22C 62D06261",8'h0d,8'h0a,
        ">>>D/P 230 53",8'h0d,8'h0a,">>>S 228",8'h0d,8'h0a,8'h0d,8'h0a,
        "00000232  06",8'h0d,8'h0a,">>>E/P 404",8'h0d,8'h0a,
        "      P      00000404      1234ABCD",8'h0d,8'h0a,
        ">>>D/P 234 D08281D0",8'h0d,8'h0a,
        ">>>D/P 238 56D07172",8'h0d,8'h0a,
        ">>>D/P 23C A2D004A2",8'h0d,8'h0a,
        ">>>D/P 240 8C2FC",8'h0d,8'h0a,
        ">>>D/P 244 4C2D0",8'h0d,8'h0a,
        ">>>D/P 248 CE2",8'h0d,8'h0a,
        ">>>D/P 24C 8E2D000",8'h0d,8'h0a,
        ">>>D/P 250 9F000000",8'h0d,8'h0a,
        ">>>D/P 254 414",8'h0d,8'h0a,
        ">>>D/P 258 4109FD0",8'h0d,8'h0a,
        ">>>D/P 25C B7CF0000",8'h0d,8'h0a,
        ">>>D/P 260 B1EFD001",8'h0d,8'h0a,
        ">>>D/P 264 54000001",8'h0d,8'h0a,
        ">>>D/P 268 0",8'h0d,8'h0a,
        ">>>S 234",8'h0d,8'h0a,8'h0d,8'h0a,"00000269  06",8'h0d,8'h0a,
        ">>>D/P 420 400",8'h0d,8'h0a,
        ">>>D/P 424 41C",8'h0d,8'h0a,
        ">>>D/G 1 420",8'h0d,8'h0a,
        ">>>D/G 2 424",8'h0d,8'h0a,
        ">>>D/P 26C D09291D0",8'h0d,8'h0a,
        ">>>D/P 270 D054FCB2",8'h0d,8'h0a,
        ">>>D/P 274 D0FCB256",8'h0d,8'h0a,
        ">>>D/P 278 5301A9DF",8'h0d,8'h0a,
        ">>>D/P 27C A3DF55D0",8'h0d,8'h0a,
        ">>>D/P 280 1",8'h0d,8'h0a,
        ">>>S 26C",8'h0d,8'h0a,8'h0d,8'h0a,"00000282  06",8'h0d,8'h0a,">>>"};
    localparam NBYTES = $bits(EXPECTED)/8;
    integer count=0, sample=0;
    reg [7:0] decoded;
    always @(negedge clk) begin
        if (sample == 0) begin
            if (tx === 0) sample=1;
        end else begin
            if (sample == BIT_CLOCKS/2 && tx !== 0) $fatal(1,"short start");
            if (sample % BIT_CLOCKS == BIT_CLOCKS/2 && sample >= BIT_CLOCKS &&
                sample < 9*BIT_CLOCKS) decoded[sample/BIT_CLOCKS-1]=tx;
            if (sample == 9*BIT_CLOCKS+BIT_CLOCKS/2) begin
                if (tx !== 1 || count >= NBYTES || decoded !== EXPECTED[(NBYTES-1-count)*8 +: 8])
                    $fatal(1,"serial byte %d got %h at %h",count,decoded,address);
                count=count+1;
                sample=0;
            end else sample=sample+1;
        end
    end
    task tick;
        begin #5 clk=1; #5 clk=0; end
    endtask
    task send_byte(input [7:0] data);
        integer bit_index;
        begin
            rx=0; repeat(BIT_CLOCKS) tick();
            for(bit_index=0;bit_index<8;bit_index=bit_index+1) begin
                rx=data[bit_index]; repeat(BIT_CLOCKS) tick();
            end
            rx=1; repeat(BIT_CLOCKS) tick();
        end
    endtask
    task wait_input(input integer expected_count);
        integer cycles;
        begin
            cycles=0;
            while ((count < expected_count || address !== 'h964) && cycles<10000) begin
                if (parity_error !== 0 || present !== 1)
                    $fatal(1,"console fetch %h",address);
                if ($test$plusargs("trace"))
                    $display("%h %h %h %h %h %h pc=%h R15=%h stream=%h",address,wbus,step_count,depth,engine.mbus,engine.rbus,pc,engine.scratch[39],engine.stream);
                tick(); cycles=cycles+1;
            end
            if (count !== expected_count || address !== 'h964 || rx_valid !== 0 ||
                framing !== 0 || overrun !== 0) $fatal(1,"receive loop %h %d expected %d flags %b%b%b cycles %d",address,count,expected_count,rx_valid,framing,overrun,cycles);
        end
    endtask
    task command(input string line, input integer result_bytes);
        integer pos, n;
        begin
            n=count;
            for(pos=0;pos<line.len();pos=pos+1) begin
                send_byte(line[pos]);
                wait_input(n+pos+1);
            end
            send_byte(13);
            wait_input(n+line.len()+result_bytes);
        end
    endtask
    task enter(input [13:0] entry);
        begin
            external_enable=1; external_address=entry; tick(); external_enable=0; #1;
        end
    endtask
    task execute(input [13:0] expected, input [3:0] sp, input valid, input [31:0] data);
        begin
            if (address !== expected || depth !== sp || commit !== 1 ||
                driven !== valid || wbus !== data)
                $fatal(1,"expected %h, at %h depth %h word %h drove %b %h",
                       expected,address,depth,word,driven,wbus);
            tick();
        end
    endtask
    integer i, cycles, tb_writes, cache_writes;
    reg [255:0] tb_seen=0;
    reg [1023:0] cache_seen=0;
    wire [7:0] row = {tb_address[31],tb_address[15:9]};
    task verify_entry(input [39:0] entry, input valid, input integer row_index);
        begin
            if (entry[38] !== valid || ^entry[39:23] !== 1 ||
                entry[22:20] !== {~^entry[19:14],~^entry[13:7],~^entry[6:0]})
                $fatal(1,"TB row %d entry %h",row_index,entry);
        end
    endtask
    task verify_memory(input valid);
        begin
            probe=1;
            for(i=0;i<1024;i=i+1) begin
                test_address=i*4; tick();
                if (cache_ready !== 1 || hit !== valid || cache_fault !== 0 ||
                    byte_fault !== 0 || (valid && cache_data !== test_address))
                    $fatal(1,"cache line %d",i);
            end
            for(i=0;i<256;i=i+1) begin
                // Verify both physical banks of the CPU's own store.
                // Each key carries the invalidated VA tag, so check
                // validity and parity independently of the tag value.
                verify_entry(engine.translations.bank[0].ram[i],valid,i);
                verify_entry(engine.translations.bank[1].ram[i],valid,i);
            end
            probe=0;
        end
    endtask
    initial begin
        // Give speculative reads defined data and hence defined cache parity.
        // Poison unused words so accidental execution cannot look like HALT.
        for(i=0;i<262144;i=i+1) ram[i]=64'hffffffffffffffff;
        tick(); reset=0; seed=1;
        // Seed both TB halves first, then every physical cache index.
        for(i=0;i<256;i=i+1) begin
            engine.translations.bank[0].ram[i]={2'b01,15'b0,3'b111,20'b0};
            engine.translations.bank[1].ram[i]={2'b01,15'b0,3'b111,20'b0};
        end
        for(i=0;i<1024;i=i+1) begin test_address=i*4; tick(); end
        seed=0; verify_memory(1); advance=1;
        enter('h81d);
        execute('h81d,0,1,0);
        advance=0; tick();
        if (long_literal !== 0) $fatal(1,"stalled literal loaded");
        advance=1; #1;
        execute('h879,1,0,0);
        execute('h87c,1,1,'h041f0000);
        if ({interrupt_stack,ipl} !== 6'h3f) $fatal(1,"PSL write");
        execute('h868,1,1,'h00800000);
        execute('h87a,2,1,0);
        if (console_write !== 1 || crar !== 2) $fatal(1,"console receive select");
        execute('h869,1,1,0);
        execute('hbee,1,1,0);
        if (address !== 'h848) $fatal(1,"cache clear entry");
        tb_writes=0; cache_writes=0; cycles=0;
        while(address !== 'h86a && cycles<3000) begin
            if (present !== 1 || parity_error !== 0 || ^address === 1'bx)
                $fatal(1,"invalid fetch %h",address);
            if (clear_tb) begin
                if (tb_seen[row] !== 0 || row !== tb_writes[7:0])
                    $fatal(1,"TB sequence at %h row %h expected %d",address,row,tb_writes);
                tb_seen[row]=1; tb_writes=tb_writes+1;
            end
            if (clear_cache) begin
                if (cache_seen[va[11:2]] !== 0 || va !== cache_writes*4)
                    $fatal(1,"cache sequence %h",va);
                cache_seen[va[11:2]]=1; cache_writes=cache_writes+1;
            end
            tick(); cycles=cycles+1;
            if (tb_writes==1 && cycles<10) begin
                advance=0; tick();
                if (clear_tb || commit) $fatal(1,"paused clear");
                advance=1; #1;
            end
        end
        if (!(&tb_seen) || !(&cache_seen) || d !== 0 || step_count !== 0)
            $fatal(1,"loop exit %h tb %d cache %d d %h step %h",address,tb_writes,cache_writes,d,step_count);
        execute('h86a,1,1,'h04000000);
        execute('h87a,2,1,0);
        if (ast_level !== 4 || word[24:20] !== 5'h1 || word[13:0] !== 'h7df ||
            address !== 'h86b || parity_error !== 0 || depth !== 1)
            $fatal(1,"PROCESS INIT entry");
        if (processor_init !== 1 || io_init !== 1) $fatal(1,"PRINIT");
        execute('h86b,1,1,3);
        if (io_init !== 0 || processor_init !== 0) $fatal(1,"reset strobe stuck");
        execute('h7df,1,1,768);
        for(i=767;i>=0;i=i-1) begin
            if (io_init !== 1 || processor_init !== 0) $fatal(1,"IOINIT %d",i);
            execute('h7e0,1,1,i);
        end
        if (io_init !== 0 || d !== 0) $fatal(1,"IOINIT exit");
        execute('h7e1,1,1,'h00800000);
        if (tu58_write !== 1 || trar !== 2) $fatal(1,"TU58 receiver");
        execute('h7e2,1,1,0);
        execute('h7e3,1,1,'h00400000);
        if (tu58_write !== 1 || trar !== 1) $fatal(1,"TU58 transmitter");
        execute('h7e4,1,1,0);
        execute('h87e,1,1,'h00c00000);
        if (console_write !== 1 || crar !== 3) $fatal(1,"console halt select");
        execute('h87f,1,1,'h00400000);
        if (address !== 'h829 || {interrupt_stack,ipl,ast_level} !== 9'h1fc)
            $fatal(1,"power-up dispatch");
        execute('h829,1,1,'hffffffff);
        if (scbb !== 'hffffffff || fpd_offset !== 3) $fatal(1,"M scratch writes");
        execute('h81e,0,1,2);
        if (pc !== 2) $fatal(1,"PC before HALT");
        execute('h807,0,1,'h16);
        if (address !== 1 || fpd_offset !== 'h16) $fatal(1,"console entry");
        wait_input(19);
        advance=0;
        repeat(10*BIT_CLOCKS) tick();
        if (count !== 19 || address !== 'h964 || pc !== 0 || depth !== 2)
            $fatal(1,"console output incomplete %d at %h",count,address);
        verify_memory(0);
        advance=1;
        send_byte(8'he8); // lowercase h with bit 7 set
        wait_input(20);
        if (engine.scratch[6] !== 32'hffffff2f || cold_writes !== 1)
            $fatal(1,"HALT not selected");
        send_byte(13);
        wait_input(25);
        if (pc !== 2 || depth !== 3) $fatal(1,"HALT return %h %h",pc,depth);
        command("e/g 5",42);
        command("d/g 5 1234abcd",5);
        if (engine.scratch[29] !== 32'h1234abcd) $fatal(1,"GPR5 deposit");
        command("E/G 5",42);
        command("D/P 1FFFFC DEADBEEF",5);
        if (ram[262143][63:32] !== 32'hdeadbeef) $fatal(1,"physical deposit");
        command("E/P 1FFFFC",42);
        if (transfers !== 2) $fatal(1,"expected two transfers, got %d",transfers);
        command("D/P 200 1",5);
        if (ram[64][31:0] !== 1 || transfers!=3) $fatal(1,"program deposit");
        command("S 200",21);
        if (instructions!=2 || pc !== 'h202 || inits!=2) $fatal(1,"START result %h",pc);
        command("C",21);
        if (instructions!=3 || pc !== 'h203 || inits!=2) $fatal(1,"CONTINUE result %h",pc);
        $display("PASS serial START and CONTINUE, DDR3 NOP/HALT/HALT, PCs 202 and 203");
        // MOVL R5,R6 / MOVL #42,R7 / MOVL #9234ABCD,R8 / HALT.
        command("D/P 204 D05655D0",5);
        command("D/P 208 8FD0572A",5);
        command("D/P 20C 9234ABCD",5);
        command("D/P 210 58",5);
        command("S 204",21);
        if (instructions!=7 || pc !== 'h212 || inits!=3 || transfers!=7 ||
            engine.scratch[30] !== 'h1234abcd || engine.scratch[31] !== 42 ||
            engine.scratch[32] !== 'h9234abcd)
            $fatal(1,"MOVL %h %h %h",engine.scratch[30],engine.scratch[31],engine.scratch[32]);
        command("E/G 8",42);
        $display("PASS native MOVL register, short literal and immediate through DDR3");
        command("D/P 214 57D756D6",5);
        command("D/P 218 0",5);
        command("S 214",21);
        if (instructions!=10 || pc !== 'h219 || inits!=4 || transfers!=9 ||
            engine.scratch[30] !== 'h1234abce || engine.scratch[31] !== 41)
            $fatal(1,"INC/DEC %h %h",engine.scratch[30],engine.scratch[31]);
        $display("PASS INCL R6 and DECL R7 preserve the register selector");
        // MOVL #3,R9 / DECL R9 / BNEQ -4 / BRB +1 / HALT / NOP / HALT.
        command("D/P 21C D75903D0",5);
        command("D/P 220 11FC1259",5);
        command("D/P 224 10001",5);
        command("S 21C",21);
        if (instructions!=20 || pc !== 'h228 || inits!=5 || transfers!=12 ||
            engine.scratch[33] !== 0) $fatal(1,"branch result %h PC %h",engine.scratch[33],pc);
        $display("PASS three DECL iterations, BNEQ taken and untaken, BRB skips HALT");
        // MOVL R5,(R1) / MOVL (R1),(R2) / MOVL (R2),R3 / HALT.
        command("D/G 1 400",5);
        command("D/G 2 404",5);
        command("D/P 228 D06155D0",5);
        command("D/P 22C 62D06261",5);
        command("D/P 230 53",5);
        command("S 228",21);
        command("E/P 404",42);
        if (instructions!=24 || pc !== 'h232 || inits!=6 || transfers!=20 ||
            engine.scratch[25] !== 'h400 || engine.scratch[26] !== 'h404 ||
            engine.scratch[27] !== 'h1234abcd || ram[128] !== 64'h1234abcd1234abcd)
            $fatal(1,"memory MOVL failure %h %h",engine.scratch[27],ram[128]);
        $display("PASS MOVL register to RAM, RAM to RAM and RAM to register via delayed DDR3");
        // MOVL (R1)+,(R2)+ / -(R2),-(R1) / R6,4(R2) / -4(R2),8(R2)
        // 4(R2),12(R2) / 8(R2),@#414 / @#410,418(PC relative) / 418(PC relative),R4.
        command("D/P 234 D08281D0",5);
        command("D/P 238 56D07172",5);
        command("D/P 23C A2D004A2",5);
        command("D/P 240 8C2FC",5);
        command("D/P 244 4C2D0",5);
        command("D/P 248 CE2",5);
        command("D/P 24C 8E2D000",5);
        command("D/P 250 9F000000",5);
        command("D/P 254 414",5);
        command("D/P 258 4109FD0",5);
        command("D/P 25C B7CF0000",5);
        command("D/P 260 B1EFD001",5);
        command("D/P 264 54000001",5);
        command("D/P 268 0",5);
        command("S 234",21);
        if (instructions!=33 || pc !== 'h269 || inits!=7 || transfers!=48 ||
            engine.scratch[25] !== 'h400 || engine.scratch[26] !== 'h404 ||
            engine.scratch[28] !== 'h1234abce || ram[129] !== 64'h1234abcd1234abce ||
            ram[130] !== 64'h1234abcd1234abce || ram[131][31:0] !== 'h1234abce)
            $fatal(1,"addressing %h %h %h",ram[129],ram[130],engine.scratch[28]);
        $display("PASS MOVL auto updates, byte/word/long displacement, absolute and PC-relative");
        // @(R1)+,@(R2)+ / @-4(R2),R4 / R6,@-4(R2) / @424(PC relative),R3
        // R5,@424(PC relative). Distinct source and pointer values check Q timing.
        command("D/P 420 400",5);
        command("D/P 424 41C",5);
        command("D/G 1 420",5);
        command("D/G 2 424",5);
        command("D/P 26C D09291D0",5);
        command("D/P 270 D054FCB2",5);
        command("D/P 274 D0FCB256",5);
        command("D/P 278 5301A9DF",5);
        command("D/P 27C A3DF55D0",5);
        command("D/P 280 1",5);
        command("S 26C",21);
        if (instructions!=39 || pc !== 'h282 || inits!=8 || transfers!=68 ||
            engine.scratch[25] !== 'h424 || engine.scratch[26] !== 'h428 ||
            engine.scratch[27] !== 'h1234abce || engine.scratch[28] !== 'h1234abcd ||
            ram[131][63:32] !== 'h1234abcd || ram[132] !== 64'h0000041c00000400)
            $fatal(1,"deferred %h %h %h",ram[131],engine.scratch[27],engine.scratch[28]);
        $display("PASS MOVL deferred postincrement, displacement and PC-relative pointers");
        if (writes != 48 || reads == 0 || (CACHED ? hits == 0 : hits != 0))
            $fatal(1,"unexpected DDR3 read/write or cache hit count");
        $display("CACHED=%d DDR3 reads=%d writes=%d hits=%d",CACHED,reads,writes,hits);
        if (count !== NBYTES) $fatal(1,"serial transcript incomplete");
        reset=1; tick(); reset=0;
        advance=1;
        for(i=0;i<4;i=i+1) begin
            panel_action=i[1:0];
            enter('h81e); execute('h81e,0,1,2);
            if (address !== 'h804+i) $fatal(1,"action %d",i);
        end
        $display("PASS INIT 081D through TB/cache, PRINIT, IOINIT, serial H, E/G, D/G, D/P and E/P via delayed DDR3");
        $finish;
    end
endmodule
