// Enter BO.CHECK_ROM with the DD header at offset 2. End each isolated
// instruction with HALT and inspect architectural state before console entry.
module instruction_fault_tb;
    reg rx_valid=0;
    reg clk=0, reset=1, external_enable=0;
    reg [13:0] external_address;
    wire [13:0] address;
    wire [31:0] pc, memory_address, wbus;
    wire [3:0] lanes;
    wire [31:0] payload;
    wire memory_request, memory_write, parity_error, unsupported, commit;
    reg [31:0] ram[0:255];
    reg peer=0, release_peer=0;
    wire granted;
    wire [31:0] va;
    reg [1:0] delay_count=0;
    wire memory_ready=memory_request && delay_count==2;
    ka750_engine #(.IMAGE("build/init.hex"), .WITH_CMI_PEER(1), .CLOCKS_PER_US(20)) cpu(
        .peer_lock_request(peer), .peer_unlock(release_peer), .peer_lock_granted(granted), .va(va),
        .fp_absent(1'b0),
        .clk(clk), .reset(reset), .advance(1'b1), .external_enable(external_enable),
        .external_address(external_address), .boot_device(2'b11), .panel_action(2'b11),
        .panel_locked(1'b0), .panel_halt(1'b0), .aclo(1'b0), .rx_valid(rx_valid), .rx_data(8'b0),
        .br_level(2'd1), .br5_vector(10'b0), .br5_grant(),
        .memscr(32'b0), .tu58_data(32'b0), .caer(4'b0), .memory_ready(memory_ready),
        .memory_nxm(1'b0), .memory_fault(1'b0), .memory_read_data(ram[memory_address[9:2]]),
        .memory_request(memory_request), .memory_write(memory_write), .memory_address(memory_address),
        .memory_lanes(lanes), .memory_write_data(payload),
        .pc(pc), .address(address), .commit(commit), .parity_error(parity_error),
        .unsupported(unsupported), .wbus(wbus));
    always @(posedge clk)
        if(reset || memory_ready) delay_count<=0;
        else if(memory_request) delay_count<=delay_count+1'b1;
    task tick;
        begin #1 clk=1; #1 clk=0; #1; end
    endtask
    task enter(input [13:0] entry);
        begin external_enable=1; external_address=entry; tick(); external_enable=0; #1; end
    endtask
    task check(input [31:0] instruction, value, input [1:0] mode,
               input [13:0] target);
        integer n;
        begin
            reset=1; tick(); reset=0;
            ram[0]='h44440000; ram[1]=instruction; ram[2]=0; ram[3]=0;
            cpu.scratch[25]=value;
            cpu.scratch[26]='hdeadbeef;
            cpu.scratch[48]='h80000400; cpu.scratch[49]='h123;
            cpu.scratch[50]='h80000800; cpu.scratch[51]='h400;
            cpu.scratch[52]='h1000; cpu.scratch[53]='h80;
            enter('h81e); tick(); enter('h817);
            cpu.status.mode=mode; cpu.status.ast_level=2; cpu.nzvc=9;
            for(n=0;n<160 && address!==target;n=n+1) begin
                if(!cpu.present || unsupported || parity_error || memory_write ||
                   (target!='h310 && (cpu.tu58_write || cpu.console_write || cpu.memscr_write)))
                    $fatal(1,"unexpected cycle %h mode %d uPC %h",instruction,mode,address);
                tick();
            end
            if(address!==target || cpu.scratch[25]!==value || cpu.scratch[26]!=='hdeadbeef ||
               cpu.status.ast_level!==2 || (target!='h310 && cpu.nzvc!==9) ||
               cpu.scratch[48]!=='h80000400 || cpu.scratch[49]!=='h123 ||
               cpu.scratch[50]!=='h80000800 || cpu.scratch[51]!=='h400 ||
               cpu.scratch[52]!=='h1000 || cpu.scratch[53]!=='h80)
                $fatal(1,"instruction %h mode %d target %h uPC %h NZVC %h",instruction,mode,target,address,cpu.nzvc);
        end
    endtask
    task contend(input bit expire);
        integer n;
        begin
            reset=1; tick(); reset=0;
            peer=1; tick(); peer=0;
            if(!granted) $fatal(1,"peer acquisition");
            enter('hcf7); // queue READ LOCK, followed by an MDR read
            for(n=0;n<12 && !cpu.memory_read_lock;n=n+1) tick();
            if(n==12) $fatal(1,"missing lock");
            for(n=0;n<(expire ? 1280 : 1279);n=n+1) begin
                if(!granted || memory_request || cpu.lock_timeout!==(n==1279))
                    $fatal(1,"lock timing %d",n);
                release_peer=!expire && n==1278;
                tick();
            end
            release_peer=0;
            if(expire) begin
                for(n=0;n<12 && address!=='h28;n=n+1) begin
                    if(memory_request) $fatal(1,"aborted cycle escaped");
                    tick();
                end
                if(address!=='h28 || !cpu.vector_written || !cpu.nxm || !cpu.bus_error)
                    $fatal(1,"lock timeout status at %h",address);
            end else begin
                if(!memory_request || granted) $fatal(1,"early release");
                for(n=0;n<10 && !memory_ready;n=n+1) tick();
                if(n==10 || cpu.vector_written || cpu.nxm) $fatal(1,"unexpected timeout");
                tick();
                peer=1; tick();
                if(granted) $fatal(1,"CPU lock was not held");
                peer=0;
            end
        end
    endtask
    task unlock(input bit cross_page, deny);
        integer n, beats;
        reg seen;
        begin
            reset=1; tick(); reset=0;
            ram[0]=0; ram[1]=0; ram[2]=0; ram[3]=0;
            enter('hcf7);
            for(n=0;n<20 && !(memory_ready && cpu.memory_read_lock);n=n+1) tick();
            if(n==20) $fatal(1,"lock acquisition");
            tick(); tick(); peer=1;
            enter('hcfa); // queue WRITE UNLOCK
            cpu.flow.va=cross_page ? 'h800001fe : 'h1e;
            cpu.scratch[1]='h12345678;
            cpu.mme=cross_page;
            cpu.translations.bank[0].ram[0]=40'h4000700005;
            cpu.translations.bank[0].ram[128]=40'h4000700005;
            cpu.translations.bank[0].ram[129]=deny ? 40'h4000700027 : 40'h4000600025;
            cpu.translations.bank[1].ram[0]=40'h8000700000;
            cpu.translations.bank[1].ram[128]=40'h8000700000;
            cpu.translations.bank[1].ram[129]=40'h8000700000;
            beats=0; seen=0; #1;
            for(n=0;n<200 && !(deny ? address=='h1583 : beats==2);n=n+1) begin
                if(granted || unsupported || parity_error || !cpu.present) $fatal(1,"unlock %h",address);
                if(address==(cross_page ? 'h026 : 'h024)) seen=1;
                if(memory_ready && memory_write) begin
                    if(deny || !seen || cpu.memory_write_unlock!==(beats==1) ||
                       memory_address!==((cross_page ? 508 : 28)+4*beats) ||
                       lanes!==(beats ? 3 : 12) ||
                       (beats ? payload[15:0]!==16'h1234 : payload[31:16]!==16'h5679))
                        $fatal(1,"unlock beat %d %h %h %h uPC %h",beats,memory_address,lanes,payload,address);
                    beats=beats+1;
                end
                tick();
            end
            if(!seen || n==200 || (deny && (beats || cpu.split_active || va!=='h800001fe)))
                $fatal(1,"unlock recovery %h %h beats %d",address,va,beats);
            tick(); peer=0;
            if(!deny && !granted) $fatal(1,"peer still blocked after unlock");
        end
    endtask
    task diagnostic_ipr(input bit tb, enabled);
        integer n;
        begin
            reset=1; tick(); reset=0;
            ram[0]='h44440000;
            ram[1]=tb ? 'hdb3b51da : 'h00523ddb;
            ram[2]=tb ? 'h0000523b : 0; ram[3]=0;
            ram[87]={enabled,31'b0};
            // MPRCHM 0E95/0EB5-0EB6 rotate by nine in opposite
            // directions. ECKAC 025 verifies the low protection and
            // modified bits. PAD<31:24> reads high (TD scan 198).
            cpu.scratch[25]=enabled ? 'hd4000045 : 'h90000032;
            cpu.scratch[45]='h100;
            cpu.scratch[48]='h80000400;
            cpu.translations.bank[0].ram[130]=40'h8000700000;
            cpu.translations.bank[1].ram[130]=40'h8000700000;
            enter('h81e);tick();enter('h817);
            for(n=0;n<200 && address!=='h310;n=n+1) begin
                if(unsupported || parity_error || !cpu.present || memory_write)
                    $fatal(1,"diagnostic IPR %h",address);
                tick();
            end
            if(n==200 || cpu.scratch[26] !== (tb ? (enabled ? 32'hd47f8045 : 32'h907f8032) : {31'b0,enabled}))
                $fatal(1,"IPR tb=%b enabled=%b R2=%h uPC=%h",tb,enabled,cpu.scratch[26],address);
        end
    endtask
    initial begin
        // Address operands cannot be register direct. Dispatch OS.ADD
        // and take IE.ADDR.MODE rather than hanging on the IRD1 order.
        check('h00005117,0,0,'hf64); // JMP R1
        check('h005251de,0,0,'hf64); // MOVAL R1,R2
        check('h003d51da,2,0,'hff8);
        check('h003d51da,1,0,'h310);
        if(!cpu.pme) $fatal(1,"PME");
        diagnostic_ipr(0,1); diagnostic_ipr(0,0); diagnostic_ipr(1,0); diagnostic_ipr(1,1);
        contend(1); contend(0);
        unlock(0,0); unlock(1,0); unlock(1,1);
        $display("PASS CMI lock contention, timeout, split unlock and denied page");
        for(integer i=0;i<8;i=i+1) begin
            check({24'h005251,5'b11100,i[2:0]},32,0,'hff8);
            check({24'h005251,5'b11100,i[2:0]},'hffffffff,0,'hff8);
        end
        for(integer i=1;i<4;i=i+1) begin
            check('h001351da,1,i,'h3b0);
            check('h005213db,0,i,'h3b0);
            check('h000551da,0,i,'h3b0);
        end
        for(integer i=5;i<8;i=i+1) check('h001351da,i,0,'hff8);
        for(integer i=8;i<=13;i=i+1)
            check({8'b0,i[7:0],16'h51da},'hffffffff,0,'hff8);
        check('h002351da,'hf05,0,'hff8);
        check('h002351da,'h100,0,'hff8);
        check('h002451da,3,0,'hff8);
        check('h005223db,0,0,'hff8);
        check('h003e51da,0,0,'hff8);
        check('h002751da,0,0,'h310);
        if(cpu.memscar!==4) $fatal(1,"CAER selected %h",cpu.memscar);
        check('h002451da,9,0,'h310);
        if(cpu.tbgdr!==9) $fatal(1,"TBDR %h",cpu.tbgdr);
        check('h001c51da,'h40,0,'h310);
        if(cpu.trar!==2) $fatal(1,"CSRS selector %h",cpu.trar);
        $display("PASS register bit bounds, IPR privilege, MBZ, direction, ASTLVL, TXDB, CSRS and TBDR");
        $finish;
    end
endmodule
