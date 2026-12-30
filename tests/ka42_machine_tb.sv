`timescale 1ns/1ps
// Exercise the same machine wrapper as MiSTer with a stalled DDR port.
module ka42_machine_tb;
    bit clk,download,loader_wr,valid;
    bit reset=1;
    reg [26:0] loader_addr;
    reg [7:0] firmware[0:393215];
    reg [63:0] mem[0:2359295],ddr_data;
    wire [7:0] panel_leds;
    bit saw_rom_leds;
    wire loaded,loader_wait,ddr_rd,ddr_we,fault;
    wire [28:0] ddr_addr;
    wire [63:0] ddr_out;
    wire [7:0] be;
    wire [31:0] pc;
    integer fd,n,steps=0;
    longint unsigned cycles=0, first_step=0, fetch_wait=0, data_wait=0;
    string path;
    import "DPI-C" function int unsigned ka42_open(input string path);
    import "DPI-C" function byte unsigned ka42_read(input int unsigned lba, offset);
    import "DPI-C" function void ka42_write(input int unsigned lba, offset, input byte unsigned data);
    integer sent=0, prompt=-1, shell=-1;
    bit [31:0] sectors;
    wire [31:0] lba;
    wire rd,wr,take;
    bit ack,writing;
    bit [9:0] count;
    wire [7:0] din;
    wire [8:0] addr=count[8:0];
    wire [7:0] dout=ack && !writing ? ka42_read(lba,{23'b0,addr}) : 0;
    wire [71:0] command={8'h0d,"0AKD 2/B"};
    bit auto_test;
    wire rx_valid=!auto_test && ((sent<9 && prompt>=0 && steps>prompt+20000*(1+sent)) ||
                  (sent==9 && shell>=0 && steps>shell+3000000));
    bit saw_root,saw_shell,saw_dz,saw_selftests,saw_scsi,saw_lan;
    always @(posedge clk) begin
        if (rx_valid && take) sent<=sent+1;
        if (banner[23:0]==">>>" && prompt<0) prompt<=steps;
        if (banner[31:0]=="C...") saw_dz<=1;
        if (banner=="B...A...9...") saw_selftests<=1;
        if (banner[63:0]=="7...6...") saw_scsi<=1;
        if (banner[63:0]=="2_..1...") saw_lan<=1;
        if (banner=="root on sd0a") saw_root<=1;
        if (banner=="for /bin/sh:" && shell<0) shell<=steps;
        if (sent==10 && banner[15:0]=="# ") saw_shell<=1;
        if (!ack && (rd || wr)) begin
            if (lba>=sectors || (rd && wr)) $fatal(1,"bad sector %d",lba);
            ack<=1; writing<=wr; count<=0;
        end else if (ack) begin
            // Host reads are pipelined one cycle by the sector RAM.
            if (writing && count!=0) ka42_write(lba,{22'b0,count}-1,din);
            if (count==(writing ? 512 : 511)) ack<=0;
            count<=count+1'b1;
        end
    end
    reg [95:0] banner;
    always @(posedge clk) if (dut.tx_valid) begin
        $write("%c",dut.tx_data); $fflush();
        banner<={banner[87:0],dut.tx_data};
    end
    // Model longer DDR responses during the firmware's Ethernet test.
    // One-cycle reads hide a descriptor polling timeout seen on MiSTer.
    bit [2:0] read_delay;
    wire delay_read = dut.board.regs.led[7:0]==8'h6e;
    bit saw_burst;
    integer elapsed_ticks=0, clock_vectors=0;
    // Count enabled intervals independently of the pending register.
    // An ICCS disable starts a new accounting period.
    always @(posedge clk) if (dut.advance) begin
        if (!dut.cpu.clock_enable) begin
            elapsed_ticks<=0;
            clock_vectors<=0;
        end else begin
            if (elapsed_ticks-clock_vectors != 32'(dut.cpu.clock_pending))
                $fatal(1,"lost clock tick, elapsed %d delivered %d pending %d",
                       elapsed_ticks,clock_vectors,dut.cpu.clock_pending);
            if (dut.clock_tick) elapsed_ticks<=elapsed_ticks+1;
            if (dut.cpu.vector_cycle && dut.cpu.accepted_ipl==22)
                clock_vectors<=clock_vectors+1;
        end
    end
    wire busy=cycles[3:0]==4'h7;
    bit [64:0] rtc;
    bit nv_mount,nv_ack,nv_writing;
    bit [9:0] nv_count;
    wire nv_load,nv_loading,nv_changed,nv_rd,nv_wr;
    wire [7:0] nv_index,nv_byte,nv_slot,nv_value,nv_din;
    bit saved,read_year,clock_warning;
    integer restored=0;
    reg [7:0] battery[0:511];
    ka42_nvram battery_slot(.clk(clk),.mount(nv_mount),.readonly(1'b0),.size(64'd512),
        .startup(!loaded),.rd(nv_rd),.wr(nv_wr),.ack(nv_ack),.buff_wr(nv_ack && !nv_writing),
        .addr(nv_count[8:0]),.dout(battery[nv_count[8:0]]),.din(nv_din),
        .loading(nv_loading),.restore(nv_load),.index(nv_index),.data(nv_byte),
        .changed(nv_changed),.slot(nv_slot),.value(nv_value),.saving());
    always @(posedge clk) begin
        if (nv_load) restored<=restored+1;
        if (nv_ack) begin
            if (nv_writing && nv_count!=0) battery[nv_count[8:0]-9'd1]<=nv_din;
            if (nv_count==(nv_writing ? 512 : 511)) begin
                nv_ack<=0;
                if (nv_writing) saved<=1;
            end
            nv_count<=nv_count+1'b1;
        end else if (nv_rd || nv_wr) begin
            nv_count<=0; nv_ack<=1; nv_writing<=nv_wr;
        end
        if (auto_test && dut.advance && dut.mem_valid && !dut.mem_write &&
            pc[31] && dut.va=='h200b0024) begin
            if (dut.io_data!==56*4) $fatal(1,"kernel year %h",dut.io_data);
            read_year<=1;
        end
        if (banner=="esystem time") clock_warning<=1;
    end
    ka42_machine dut(.autoboot(auto_test),.rtc(rtc),.watch_mode(2'd2),.nv_load(nv_load),
        .nv_index(nv_index),.nv_byte(nv_byte),
        .nv_changed(nv_changed),.nv_slot(nv_slot),.nv_value(nv_value),.net_enabled(1'b0),.clk(clk),.reset(reset || nv_loading),.download(download),
        .loader_wr(loader_wr),.loader_addr(loader_addr),
        .loader_data(firmware[loader_addr[18:0]]),.loader_wait(loader_wait),
        .panel_leds(panel_leds),.loaded(loaded),.sectors(sectors),.protected_disk(1'b0),.secondary_protect(1'b1),.secondary_sectors(32'd0),.target(),
        .ack(ack),.buff_wr(ack && !writing),.addr(addr),.dout(dout),.din(din),
        .rd(rd),.wr(wr),.lba(lba),.take(take),
        .rx_valid(rx_valid),.rx_data(sent==9 ? 8'h0d : command[sent*8+:8]),.tx_busy(1'b0),.fault(fault),.pc(pc),
        .busy(busy),.valid(valid),.ddr_data(ddr_data),.ddr_rd(ddr_rd),
        .ddr_we(ddr_we),.ddr_addr(ddr_addr),.ddr_out(ddr_out),.be(be));
    always @(posedge clk) begin
        cycles<=cycles+1;
        if (dut.advance) begin
            if (steps==0) first_step<=cycles;
            steps<=steps+1;
        end else if (steps!=0 && !dut.complete) begin
            if (dut.bridge.state==2 ? !dut.bridge.resident : dut.bridge.fetching)
                fetch_wait<=fetch_wait+1;
            else data_wait<=data_wait+1;
        end
        if (loaded && panel_leds==8'hf0) saw_rom_leds<=1;
        if (fault) $fatal(1,"board PC %h uPC %h VA %h step %d",pc,dut.cpu.upc,dut.va,steps);
        if (dut.dma_hold) begin
            if (dut.mem_lock || dut.mem_valid || dut.cpu.retired)
                $fatal(1,"CPU active during LANCE bus grant");
            if (dut.dma && dut.advance) saw_burst<=1;
        end
        valid<=read_delay==1;
        if (read_delay!=0) read_delay<=read_delay-1'b1;
        if (ddr_rd && !busy) begin
            if (read_delay!=0) $fatal(1,"overlapping DDR reads");
            if (delay_read) read_delay<=6;
            else valid<=1;
        end
        if (ddr_rd || ddr_we) begin
            if ({ddr_addr,3'b0} < 32'h30000000 || {ddr_addr,3'b0} >= 32'h31200000 || (ddr_addr[21:0]>=2277376 && ddr_addr[28:10]!=19'h188ff))
                $fatal(1,"DDR range %h",ddr_addr);
            if (!busy && ddr_rd) ddr_data<=mem[ddr_addr[21:0]];
            if (!busy && ddr_we)
                for (integer j=0;j<8;j++)
                    if (be[j]) mem[ddr_addr[21:0]][j*8+:8]<=ddr_out[j*8+:8];
        end
    end
    task tick;
        begin #1 clk=1; #1 clk=0; #1; end
    endtask
    initial begin : board_run
        if ($value$plusargs("hdd=%s",path)) begin
            sectors=ka42_open(path);
            if (sectors==0) $fatal(1,"expected writable raw disk image");
        end
        fd=$fopen("../ka42a/VAXstation.rom","rb");
        if (fd==0 || $fread(firmware,fd)!=393216) $fatal(1,"firmware size");
        $fclose(fd);
        repeat(4) tick();
        auto_test=$value$plusargs("nvr=%s",path);
        if (auto_test) begin
            fd=$fopen(path,"rb");
            if (fd==0 || $fread(battery,fd)!=512 || sectors==0) $fatal(1,"need NVR and HDD");
            $fclose(fd);
            rtc={1'b1,64'h4002261229163555};
            nv_mount=1; tick(); nv_mount=0;
            repeat (800) tick();
            if (restored!=242 || nv_loading) $fatal(1,"NVRAM restore");
            for (n=14;n<256;n++)
                if (dut.board.watch_chip.ram[n]!==battery[n]) $fatal(1,"NVRAM slot %d",n);
        end
        reset=0;download=1;
        tick();
        for (n=0;n<393216;n++) begin
            while(loader_wait) tick();
            loader_addr=n[26:0];
            loader_wr=1;tick();loader_wr=0;
        end
        while(loader_wait) tick();
        download=0;tick();
        if (!loaded) $fatal(1,"loader");
        if (panel_leds!==8'hff) $fatal(1,"panel reset");
        while (steps<65000000 && cycles<320000000 && banner!="KA42-A  V1.3") tick();
        if (banner!=="KA42-A  V1.3")
            $fatal(1,"timeout PC %h uPC %h cycles %d",pc,dut.cpu.upc,cycles);
        if (mem[2358275]!==64'h4b413432304e0101 || mem[2358276][31:0]==0)
            $fatal(1,"missing KA42 Ethernet mailbox or heartbeat");
        if (!saw_rom_leds) $fatal(1,"missing ROM start LED pattern");
        if (!dut.board.lines[60]) $fatal(1,"DZ setup");
        $display("PASS MiSTer ROM loader, stalled DDR, KA42-A firmware at %h after %d steps, %d system clocks",pc,steps,cycles);
        $display("Startup %0d clocks, CPU %0d clocks, instruction waits %0d, data waits %0d",
                 first_step,cycles-first_step,fetch_wait,data_wait);
        if (auto_test) begin
            while (banner!="em type: ffs" && steps<1100000000) tick();
            if (!saw_dz) $fatal(1,"KA42 DZ self-test failed");
            if (!saw_selftests) $fatal(1,"KA42 memory, MMU or floating point self-test failed");
            if (!saw_scsi || !saw_lan || !saw_burst)
                $fatal(1,"KA42 SCSI %b Ethernet %b burst %b",saw_scsi,saw_lan,saw_burst);
            if (!saw_root || sent!=0 || banner!="em type: ffs") $fatal(1,"automatic boot");
            repeat (9000000) tick();
            if (!saved || !read_year || clock_warning) $fatal(1,"save %b year %b fallback %b",saved,read_year,clock_warning);
            for (n=0;n<256;n++)
                if (battery[n]!==~battery[n+256]) $fatal(1,"torn NVRAM save");
            if (clock_vectors<100) $fatal(1,"missing interval interrupts");
            $display("PASS enabled clock ticks %d delivered %d pending %d",
                     elapsed_ticks,clock_vectors,dut.cpu.clock_pending);
            $display("PASS MiSTer DKA0 from NVRAM with no operator input");
        end else if (sectors!=0) begin
            while (!saw_shell && steps<1200000000 && cycles<64'd7000000000) tick();
            if (!saw_shell || !saw_root) $fatal(1,"disk boot stopped at %h after %d steps, %d system clocks",pc,steps,cycles);
            $display("PASS MiSTer DDR, DKA0, sd0a and single-user shell");
        end
        $finish;
    end
endmodule
