`timescale 1ns/1ps
module cvax_powerup_tb #(parameter bit SERIAL_CONSOLE = 0, parameter bit KEYBOARD = 0, parameter bit CFPA = 1, parameter bit GPX = 0, parameter bit SPX = 0, parameter integer RAM_MB = 16);
    localparam [71:0] BOOT_SINGLE = {8'h0d,"0AKD 2/B"};
    reg halt_test, reboot_test, autoboot_test, saw_halt, warm_block, warm_root, warm_ffs;
    string setup_command;
    integer setup_sent;
    reg single_test, login_test, saw_ffs, saw_shell;
    wire login_done=saw_ffs && saw_root && saw_user && serial_tail[47:0]=="login:";
    longint shell_cycle, command_cycle;
    integer written_sectors;
    reg write_test, readback_test;
    string shell_command;
    // Require a distinct output line so terminal echo cannot satisfy the test.
    wire marker = sent>10 && serial_tail[111:0]=={16'h0d0a,"KA42-persist"};
    wire single_done = saw_ffs && saw_shell && saw_root && saw_user &&
                       (!(write_test || readback_test) || marker) &&
                       (!(halt_test || reboot_test) || (saw_halt &&
                        (autoboot_test ? warm_ffs : serial_tail[23:0]==">>>")));
    localparam [71:0] BOOT_SECOND = {8'h0d,"001AKD B"};
    localparam [55:0] BOOT_COMMAND = {8'h0d,"0AKD B"};
    reg [159:0] serial_tail;
    reg serial_test, saw_install, saw_ka420, saw_si0, saw_si1;
    reg installer_test, saw_root, saw_user, saw_english, saw_main;
    integer serial_file;
    longint language_cycle;
    wire installer_done = saw_root && saw_user && saw_english && saw_main;
    wire serial_done = saw_install && saw_ka420 && saw_si0 && saw_si1 && (!installer_test || installer_done);
    longint prompt_cycle, question_cycle;
    reg clk = 0, reset = 1, hold = 0, ready = 0;
    reg [7:0] rom [0:262143];
    wire [47:0] instruction;
    wire [31:0] mem_rdata, mem_wdata, va;
    wire mem_valid, mem_ready, mem_write, mem_lock;
    wire [1:0] mem_size;
    wire [31:0] halt_code, led, p1lr;
    wire zap_tb;
    wire io_ready, dz_clear, io_reset;
    wire [31:0] io_data;
    wire [15:0] cursor_command;
    wire [7:0] interrupt_mask;
    wire [63:0] lines;
    wire irq_ack;
    wire [2:0] irq_source;
    wire [4:0] irq_level;
    // KA42 vector table starts at ROM offset 0x20. DZ transmit and receive are sources 6 and 7.
    wire [17:0] vector_offset = 18'h20 + {13'b0,irq_source,2'b0};
    wire [9:0] irq_vector = {rom[vector_offset+1][1:0],rom[vector_offset]};
    wire dma_valid, dma_write, dma_byte, dma_ready;
    wire [24:0] dma_addr;
    wire [15:0] dma_wdata, dma_rdata;
    reg keys, boot_disk, kernel_test;
    wire kernel_done = !mapen && pc==32'h800ad098 && instruction==48'h69ef9e5152c0 && request && dut.fetch_ready &&
                       dut.iid && !dut.load_id;
    longint scheduled;
    // Main keyboard 3, Return, then B DKA0 and Return.
    localparam [71:0] KEY_CODES=72'hbd_ef_c2_e7_cd_d4_d9_bd_cb;
    integer sent, clock_vectors, disk_bytes;
    reg saw_block_zero;
    reg rx_valid=0;
    reg [7:0] rx_data=0;
    wire rx_accept,tx_valid;
    wire [1:0] tx_channel;
    wire [7:0] tx_data;
    localparam [31:0] RAM_BYTES=RAM_MB*1048576;
    localparam [2:0] MEMORY_CODE=3'(RAM_MB/4-1);
    reg [7:0] storage_rom[0:131071];
    wire read_request, clock_tick;
    wire [31:0] sector;
    wire [8:0] byte_offset;
    reg [31:0] sectors;
    reg [7:0] media[0:4194303];
    string media_file, serial_path;
    import "DPI-C" function int unsigned ka42_open_readonly(input string path);
    import "DPI-C" function int unsigned ka42_open(input string path);
    import "DPI-C" function byte unsigned ka42_read(input int unsigned lba, offset);
    import "DPI-C" function void ka42_write(input int unsigned lba, offset, input byte unsigned data);
    import "DPI-C" function int unsigned ka42_open_secondary(input string path);
    import "DPI-C" function byte unsigned ka42_read_secondary(input int unsigned lba, offset);
    import "DPI-C" function void ka42_write_secondary(input int unsigned lba, offset, input byte unsigned data);
    reg [31:0] second_sectors;
    wire writable_second = second_sectors!=0;
    wire secondary, write_request, write_strobe;
    wire [7:0] write_data;
    reg [31:0] hdd_sectors;
    reg readonly_disk;
    wire file_disk = hdd_sectors!=0;
    wire writable = file_disk && !readonly_disk;
    reg boot_dka100;
    wire boot_secondary = boot_dka100 || (writable && sectors!=0);
    wire [31:0] command_len = (boot_secondary || single_test) ? 9 : 7;
    wire [7:0] media_data = secondary && writable_second ?
        (read_request ? ka42_read_secondary(sector,{23'd0,byte_offset}) : 8'd0) :
        file_disk && !secondary ?
        (read_request ? ka42_read(sector,{23'd0,byte_offset}) : 8'd0) :
        media[{sector[12:0],byte_offset}];
    always @(posedge clk) if (write_strobe) begin
        if (!write_request || (secondary ? !writable_second : !writable)) $fatal(1,"write protected");
        if (secondary) ka42_write_secondary(sector,{23'd0,byte_offset},write_data);
        else ka42_write(sector,{23'd0,byte_offset},write_data);
        if (&byte_offset) $display("DKA%0d wrote LBA %0d PC=%h",secondary ? 100 : 0,sector,pc);
    end
    wire buffer_wait, mem_parity;
    wire [63:0] ram_line,read_line;
    wire [7:0] cadr;
    wire primary_miss=0;
    wire [1:0] primary_fault=0;
    reg storage_present;
    wire [15:0] storage_word;
    localparam bit GRAPHICS=GPX || SPX;
    integer graphics_reads=0, graphics_writes=0, graphics_prompts=0;
    bit graphics_power_ok, graphics_repeat_ok, graphics_ok, graphics_trace;
    reg [7:0] gpx_rom[0:65535];
    reg [7:0] spx_rom[0:131071];
    wire [15:0] storage_data = SPX && va[19:18]==1 ? {spx_rom[{storage_word,1'b1}],spx_rom[{storage_word,1'b0}]} :
                               GPX && va[19:18]==1 ? {8'hff,gpx_rom[storage_word]} :
                               {storage_rom[{storage_word,1'b1}],storage_rom[{storage_word,1'b0}]};
    ka42a_io #(.GPX(GPX),.SPX(SPX),.SERIAL_CONSOLE(SERIAL_CONSOLE),.KEYBOARD(KEYBOARD)) board(clk,reset,mem_valid,mem_write,va,mem_wdata,mem_size,
                   io_ready,io_data,halt_code,led,cursor_command,lines,dz_clear,io_reset,interrupt_mask,irq_ack,irq_level,irq_source,
                   dma_valid,dma_write,dma_byte,dma_addr,dma_wdata,dma_ready,dma_rdata,
                   rx_valid,SERIAL_CONSOLE ? 2'd3 : 2'd0,rx_data,rx_accept,tx_valid,tx_channel,tx_data,
                   storage_present,storage_word,storage_data,buffer_wait,
                   file_disk ? hdd_sectors : sectors,read_request,sector,byte_offset,media_data,1'b1,clock_tick,
                   !writable,!writable_second,writable_second ? second_sectors : writable ? sectors : 0,secondary,write_request,write_strobe,write_data,
                   1'b0,1'b0,1'b0,1'b0,8'd0,,,,,,1'b0,
                   1'b0,56'd0,1'b0,1'b0,8'd0,8'd0,,,,mem_parity,ram_line,read_line,
                   32'd0,1'b1,8'd0,,,,,,25'd0,1'b0,1'b0,,,,,1'b0,8'd0,,MEMORY_CODE,,);
    wire rom_read = !mem_write && va[31:18] == 14'h801 && mem_size <= 2;
    // Byte-addressed test memory. Keep installed DRAM and the 256 KiB
    // monochrome diagnostic aperture separate even at the wrap boundary.
    reg [7:0] ram [0:RAM_BYTES+262143];
    wire [31:0] dma_index = {7'b0,dma_addr};
    assign dma_ready = !mem_lock && !(mem_valid && ram_sel);
    assign dma_rdata = {ram[dma_index+1],ram[dma_index]};
    wire video_ram = va[31:18] == 14'hc00;
    wire [31:0] last_byte = va + ((1 << mem_size) - 1);
    wire ram_sel = (va < RAM_BYTES && last_byte < RAM_BYTES) ||
                   (video_ram && last_byte[31:18] == 14'hc00);
    wire [31:0] ra = video_ram ? (RAM_BYTES + {14'b0,va[17:0]}) : va;
    wire [31:0] base_line = {7'b0,va[24:3],3'b0};
    assign ram_line = {ram[base_line+7],ram[base_line+6],ram[base_line+5],ram[base_line+4],
                       ram[base_line+3],ram[base_line+2],ram[base_line+1],ram[base_line]};
    wire [31:0] ram_data = {mem_size == 2 ? {ram[ra+3],ram[ra+2]} : 16'b0,
                            mem_size >= 1 ? ram[ra+1] : 8'b0,ram[ra]};
    always @(posedge clk) begin
        if (dma_valid && dma_ready && dma_write) begin
            ram[dma_index] <= dma_wdata[7:0];
            if (!dma_byte) ram[dma_index+1] <= dma_wdata[15:8];
        end
        if (mem_valid && ram_sel && mem_write) begin
            ram[ra] <= mem_wdata[7:0];
            if (mem_size >= 1) ram[ra+1] <= mem_wdata[15:8];
            if (mem_size == 2) begin
                ram[ra+2] <= mem_wdata[23:16];
                ram[ra+3] <= mem_wdata[31:24];
            end
        end
    end
    assign mem_ready = io_ready || rom_read || (ram_sel && !buffer_wait);
    assign mem_rdata = io_ready ? io_data : ram_sel ? ram_data : rom_read ? (mem_size == 2 ?
        {rom[va[17:0]+3],rom[va[17:0]+2],rom[va[17:0]+1],rom[va[17:0]]} :
        {16'b0,mem_size == 1 ? rom[va[17:0]+1] : 8'b0,rom[va[17:0]]}) : io_data;
    wire [31:0] pc, psl, sp, savepc, savepsl, viba, ipr_data;
    wire [10:0] upc;
    wire [40:0] mib;
    wire [3:0] ipr;
    wire request, physical_request, flush_fetch, unsupported, retired, mapen, prefetch, clear_buffers,
         clear_mmgt_td, clear_state54, map_jizj, ipr_write;
    cvax_powerup #(.CFPA(CFPA)) dut(.*);
    integer fd, count, mode, writes, transfers, loops, line_count;
    longint n, steps, instructions;
    reg saw_reset, saw_zap, saw_clear, saw_branch;
    localparam [63:0] PARAMETERS = 64'h1c1b171a1cd91c18;
    task check_bus(input wr, input [1:0] size, input [31:0] addr, data);
        begin
            if ({mem_write,mem_size,va} !== {wr,size,addr} ||
                (wr ? mem_wdata : mem_rdata) !== data)
                $fatal(1,"transfer %0d: write=%b size=%d addr=%h data=%h",
                       transfers,mem_write,mem_size,va,wr ? mem_wdata : mem_rdata);
        end
    endtask
    localparam PAGES = 721+RAM_MB;
    localparam FIRST_PAGE = RAM_BYTES-PAGES*512, PAGE_TRANSFERS = PAGES*45;
    integer last_timer, tx_irqs, rx_irqs, returns, vector_reads, video_writes, nv_patterns;
    reg [31:0] slot14, slot15, slot41;
    longint max_steps;
    reg extended, mmu_test, lan_test;
    integer fp_count, fp_loops;
    reg seen_lock, seen_unlock, seen_fp_handler, memory_ok, fp_end;
    longint timer_start;
    reg [7:0] nar_seen;
    wire lan_done = request && dut.fetch_ready && dut.iid && !dut.load_id &&
                    pc == 32'h20044e35;
    reg saw_mapped_fetch, saw_split, saw_acv, saw_chmk, saw_handler;
    wire mmu_done = saw_chmk && saw_handler && pc == 32'h80000786 &&
                    request && dut.fetch_ready && dut.iid && !dut.load_id;
    integer page_reads;
    localparam WORDS = PAGES*128, SWEEPS = 34 + PAGE_TRANSFERS + WORDS;
    // Firmware walks the same region in both directions. In particular
    // CMPL (R2),(R2) must issue two reads, even for identical addresses.
    task check_sweep(input integer index);
        integer offset, beat;
        reg [31:0] addr;
        begin
            offset = index % (4*WORDS);
            beat = offset % 4;
            addr = FIRST_PAGE + (offset/4)*4;
            if (index < 4*WORDS)
                check_bus(beat==3,2,addr,beat==3 ? 'h55555555 : 'haaaaaaaa);
            else if (index < 8*WORDS)
                check_bus(beat==3,2,RAM_BYTES-4-(offset/4)*4,beat==3 ? 'haaaaaaaa : 'h55555555);
            else if (index < 9*WORDS)
                check_bus(1,2,FIRST_PAGE+4*(index-8*WORDS),'h01010101);
            else if (index < 11*WORDS)
                check_bus(0,2,FIRST_PAGE+4*((index-9*WORDS)/2),'h01010101);
            else check_bus(1,2,FIRST_PAGE+4*(index-11*WORDS),0);
        end
    endtask

    task check_page(input integer index);
        integer base, test;
        reg [63:0] pair;
        begin
            base = FIRST_PAGE + 512*(index/45);
            test = (index%45)/5;
            pair = 64'h3333333333333333;
            if (test < 4) pair[8*test +: 32] = 32'hd617b2d8;
            else pair[8*(test-4) +: 16] = 16'hd617;
            case (index%5)
                0: check_bus(1,2,base,'h33333333);
                1: check_bus(1,2,base+4,'h33333333);
                2: if (test < 4) check_bus(1,2,base+test,'hd617b2d8);
                   else check_bus(1,1,base+test-4,'hd617);
                3: check_bus(0,2,base,pair[31:0]);
                4: check_bus(0,2,base+4,pair[63:32]);
            endcase
        end
    endtask
    reg [23:0] iprs;
    reg [3:0] events;
    reg [31:0] initial_psl, expected_psl;
    reg verbose;
    reg [10:0] held_pc;
    reg [2:0] held_top;
    wire [31:0] fetch_address;
    assign instruction = fetch_address >= 'h20040000 && fetch_address <= 'h2007fffa ?
                         {rom[fetch_address[17:0]+5],rom[fetch_address[17:0]+4],rom[fetch_address[17:0]+3],rom[fetch_address[17:0]+2],rom[fetch_address[17:0]+1],rom[fetch_address[17:0]]} :
                         fetch_address <= RAM_BYTES-6 ?
                         {ram[fetch_address+5],ram[fetch_address+4],ram[fetch_address+3],ram[fetch_address+2],ram[fetch_address+1],ram[fetch_address]} : 48'b0;
    task little32(input [31:0] value);
        $fwrite(fd,"%c%c%c%c",value[7:0],value[15:8],value[23:16],value[31:24]);
    endtask
    // Encode the KA42 monochrome plane as a one-bit bottom-up BMP.
    // The origin register counts groups of eight lines. Within each
    // byte the KA42 displays bit zero first, BMP displays bit seven first.
    task frame(input verify_menu);
        integer x,y;
        reg [7:0] bits, pixel_byte;
        integer title_sum, loader_sum, row, line_y;
        integer menu_sum[0:15], prompt_sum[0:15];
        reg menu_found, prompt_found;
        begin
            loader_sum=0;
            for (row=0;row<16;row=row+1) begin
                prompt_sum[row]=0;
                menu_sum[row]=0;
            end
            title_sum=0;
            fd=$fopen("build/cvax/console.bmp","wb");
            if (fd==0) $fatal(1,"cannot create console.bmp");
            $fwrite(fd,"BM");
            little32(62+864*128); little32(0); little32(62);
            little32(40); little32(1024); little32(864); little32('h10001);
            little32(0); little32(864*128); little32(0); little32(0);
            little32(2); little32(2); little32(0); little32('hffffff);
            for(y=863;y>=0;y=y-1) for(x=0;x<128;x=x+1) begin
                bits=ram[RAM_BYTES+(((y+8*int'(board.video_origin))&2047)*128)+x];
                pixel_byte={bits[0],bits[1],bits[2],bits[3],bits[4],bits[5],bits[6],bits[7]};
                $fwrite(fd,"%c",pixel_byte);
                if (y>=70 && y<87 && x<89) loader_sum=loader_sum+((y-70)*89+x+1)*int'(pixel_byte);
                if (y>=24 && y<48) title_sum=title_sum+((y-24)*128+x+1)*int'(pixel_byte);
                // Each diagnostic summary line shifts the menu and prompt
                // down by one 22-pixel text row. Keep the same pixel checks.
                if (verify_menu) for (row=0;row<16;row=row+1) begin
                    line_y=y-22*(row-9);
                    if (line_y>=574 && line_y<594 && x<5)
                        prompt_sum[row]=prompt_sum[row]+((line_y-574)*5+x+1)*int'(pixel_byte);
                    if (line_y>=335 && line_y<523)
                        menu_sum[row]=menu_sum[row]+((line_y-335)*128+x+1)*int'(pixel_byte);
                end
            end
            $fclose(fd);
            if ($test$plusargs("loader_test")) begin
                if (loader_sum!==25904389 || !saw_block_zero || disk_bytes<90000 ||
                    clock_vectors<100 || sent!=18 || unsupported || (mem_valid && !mem_ready))
                    $fatal(1,"DKA0 bytes=%0d ticks=%0d banner=%0d",disk_bytes,clock_vectors,loader_sum);
                $display("PASS NetBSD/vax loader banner, %0d DKA0 bytes, %0d clock vectors",disk_bytes,clock_vectors);
            end
            if (verify_menu) begin
                menu_found=0;
                prompt_found=0;
                for (row=0;row<16;row=row+1) if (menu_sum[row]===1417470794) begin
                    menu_found=1;
                    if (prompt_sum[row]===41824) prompt_found=1;
                end
                if (title_sum !== 8149911 || !menu_found || led[7:0] != 'h77 ||
                    unsupported || (mem_valid && !mem_ready))
                    $fatal(1,"KA42-A language screen title=%d menu found=%b LED=%h",title_sum,menu_found,led[7:0]);
                $display("PASS KA42-A V1.3 title and language menu in video RAM");
                if (keys) begin
                    if (sent != 4 || !prompt_found)
                        $fatal(1,"keyboard bytes=%0d prompt found=%b",sent,prompt_found);
                    $display("PASS LK201 English selection and KA42-A >>> console prompt");
                end
            end
        end
    endtask
    task tick;
        begin
            #5 clk = 1;
            #5 clk = 0;
        end
    endtask
    always @(posedge clk) begin
        // DMA can transfer the first command byte while the CPU is stalled.
        if (!reset && storage_present && board.ack && board.req && board.phase==2) begin
            if (board.busy0 && board.dka0.pos==0)
                $display("DKA0 command %h PC=%h",board.initiator_data,pc);
            if (board.secondary && board.dka100.pos==0)
                $display("DKA100 command %h PC=%h",board.initiator_data,pc);
        end
        if (!reset && SERIAL_CONSOLE && tx_valid && tx_channel==3) begin
            $write("%c",tx_data);
            $fwrite(serial_file,"%c",tx_data);
            if (tx_data==10) $fflush(serial_file);
            serial_tail={serial_tail[151:0],tx_data};
            if (GRAPHICS && prompt_cycle<0 && serial_tail[23:0]==">>>" && serial_tail[31:24]!="?") begin
                graphics_prompts=graphics_prompts+1;
                if (graphics_prompts==2) begin
                    setup_command="T 50\r";
                    setup_sent=0;
                end
                $fflush();
            end
            if (GRAPHICS && serial_tail[31:0]=="4...") begin
                if (graphics_prompts==0) graphics_power_ok=1;
                if (graphics_prompts==1) graphics_repeat_ok=1;
            end
            if (graphics_prompts==2 &&
                ((GPX && serial_tail[143:0]=="8PLN     0000.0001") ||
                 (SPX && serial_tail[143:0]=="SPGFX    0000.0001")))
                graphics_ok=1;
            if (serial_tail[159:0]=="NetBSD 9.5 (INSTALL)") saw_install=1;
            if (serial_tail[87:0]=="KA420, CVAX") saw_ka420=1;
            if (serial_tail[135:0]=="scsibus0: waiting") saw_si0=1;
            if (serial_tail[135:0]=="scsibus1: waiting") saw_si1=1;
            if (serial_tail[95:0]==((single_test || login_test) ? "root on sd0a" : "root on md0a")) saw_root=1;
            if ((single_test || login_test) && serial_tail[159:0]=="ile system type: ffs") saw_ffs=1;
            if (warm_block && serial_tail[95:0]=="root on sd0a") warm_root=1;
            if (warm_root && serial_tail[159:0]=="ile system type: ffs") warm_ffs=1;
            if (single_test && serial_tail[95:0]=="for /bin/sh:" && shell_cycle<0)
                shell_cycle=steps;
            if (single_test && shell_cycle>=0 && sent==10 && serial_tail[15:0]=="# ") saw_shell=1;
            if (serial_tail[119:0]=="ages in English") saw_english=1;
            // Sysinst positions the cursor on the default language
            // after drawing the entire dialog. Allow the tty to settle.
            if (saw_english && serial_tail[63:0]=={8'h1b,"[14;18H"} && language_cycle<0)
                language_cycle=steps;
            if (sent==command_len+1 && serial_tail[95:0]=="Utility menu") saw_main=1;
            if (serial_tail[31:0]=="?>>>") question_cycle=steps;
            else if (serial_tail[23:0]==">>>" && prompt_cycle<0) begin
                prompt_cycle=steps;
                $display(" serial prompt at %0d",steps);
            end
        end
        if (!reset && saw_root && mapen && psl[25:24]==3 && request &&
            dut.iid && dut.fetch_ready && dut.retired && !dut.load_id && !dut.bad_decode)
            saw_user=1;
        if (!reset && write_strobe && &byte_offset) written_sectors=written_sectors+1;
        if (!reset && read_request && board.ack) begin
            disk_bytes=disk_bytes+1;
            if (sector==0 && byte_offset==511) begin
                saw_block_zero=1;
                if (saw_halt) warm_block=1;
            end
            if (byte_offset==0) $display("DKA%0d read LBA %0d PC=%h",secondary ? 100 : 0,sector,pc);
        end
        if (!reset && dut.vector_cycle && dut.accepted_ipl==22)
            clock_vectors=clock_vectors+1;
        if (reset) begin
            prompt_cycle = -1; question_cycle = -1;
            language_cycle = -1;
            command_cycle=-1; written_sectors=0;
            saw_ffs=0; saw_shell=0; shell_cycle=-1; saw_root=0; saw_user=0; saw_english=0; saw_main=0;
            serial_tail = 0;
            saw_install=0; saw_ka420=0; saw_si0=0; saw_si1=0;
            clock_vectors = 0;
            disk_bytes = 0;
            saw_block_zero = 0;
            seen_lock = 0;
            fp_count=0; fp_loops=0;
            seen_unlock = 0;
            seen_fp_handler = 0;
            memory_ok = 0; fp_end = 0; timer_start = 0;
            nar_seen = 0;
            writes = 0;
            iprs = 0;
            events = 0;
            steps = 0;
            instructions = 0;
            page_reads = 0;
            saw_mapped_fetch = 0;
            saw_split = 0;
            saw_acv = 0;
            saw_chmk = 0;
            saw_handler = 0;
            transfers = 0;
            tx_irqs = 0;
            rx_irqs = 0;
            returns = 0;
            vector_reads = 0;
            video_writes = 0;
            nv_patterns = 0;
            last_timer = 0;
            loops = 0;
            line_count = 0;
            saw_reset = 0;
            saw_zap = 0;
            saw_clear = 0;
            saw_branch = 0;
        end else if (retired) begin
            if (verbose && (steps < 350 || (steps > 1015135 && steps < 1015170))) $display("%2d uPC=%03h MIB=%011h PC=%08h PSL=%08h",steps,upc,mib,pc,psl);
            if (request && dut.fetch_ready && dut.iid && !dut.load_id && !dut.bad_decode) begin
                if (verbose && (steps < 350 || (steps > 1015135 && steps < 1015170))) $display("IID %0d PC=%h opcode=%h",instructions+1,pc,instruction[7:0]);
                // KA42-A V1.3 test exit, last TSTF and interval measurement.
                if (pc == 32'h20042bf7) memory_ok = dut.rf[0]==1;
                if (pc == 32'h2004391d) timer_start=steps;
                if (pc == 32'h20043937) $display("TEST 8 measured %0d ticks in %0d cycles",dut.rf[2],steps-timer_start);
                if (pc == 32'h2004cce8) seen_fp_handler = 1;
                instructions = instructions + 1;
            end
            if (mmu_test) begin
                if (mapen && request && dut.fetch_ready && pc == 'h8000001e &&
                    fetch_address == 'h21e) saw_mapped_fetch = 1;
                if (dut.split && mem_valid && mem_write) saw_split = 1;
                if (upc == 'h147 && dut.backup_pc == 'h800005d6 && dut.va_base == 'h80003c00)
                    saw_acv = 1;
                if (upc == 'h4b8 && dut.backup_pc == 'h80000784) saw_chmk = 1;
                if (saw_chmk && pc == 'h80000788 && request && dut.fetch_ready) saw_handler = 1;
            end
            if (extended && upc == 11'h124)
                $display("Fault PC=%h VA=%h",dut.backup_pc,dut.va_base);
            if (extended && request && dut.iid && !dut.load_id && dut.fetch_ready &&
                mapen && pc >= 'h80001600 && pc < 'h800016a0)
                $display("MM diagnostic PC=%h R0=%h R6=%h R7=%h R8=%h R9=%h R12=%h",pc,
                         dut.rf[0],dut.rf[6],dut.rf[7],dut.rf[8],dut.rf[9],dut.rf[12]);
            if (extended && (dut.spte || dut.ppte) && mem_valid) begin
                if (page_reads < 100)
                    $display("Page walk PC=%h uPC=%h address=%h PTE=%h",pc,upc,va,mem_rdata);
                page_reads = page_reads + 1;
            end
            if (irq_ack) begin
                case (irq_vector)
                    'h3fc: if (!storage_present || irq_source != 0) $fatal(1,"unexpected SCSI interrupt");
                    'h3f8: if (!storage_present || irq_source != 1) $fatal(1,"unexpected SCSI interrupt");
                    'h250: if (!extended || irq_source != 5) $fatal(1,"unexpected Ethernet interrupt");
                    'h248: if (!GRAPHICS || irq_source != 2 || irq_level != 20) $fatal(1,"unexpected graphics interrupt");
                    'h244: if (irq_source != 3 || irq_level != 20) $fatal(1,"unexpected vertical sync");
                    'h2c4: tx_irqs = tx_irqs+1;
                    'h2c0: rx_irqs = rx_irqs+1;
                    default: $fatal(1,"unexpected interrupt %h",irq_vector);
                endcase
            end
            if (upc == 'h184) returns = returns+1;
            if (zap_tb) saw_zap = 1;
            if (io_reset) saw_reset = 1;
            if (dz_clear) saw_clear = 1;
            if (upc == 11'h504) loops = loops + 1;
            if (upc == 11'h100 && pc == 32'h200400e0 && psl[3:0] == 4) saw_branch = 1;
            if (mem_valid && mem_ready) begin
                if (storage_present && va[31:9]==23'h100600 && mem_write &&
                    va[7:0]==8'h80 && mem_wdata[6] && |mem_wdata[5:0])
                    $display("SCSI select mask %h on controller %b PC=%h",mem_wdata[7:0],va[8],pc);
                if (mem_lock && !mem_write) seen_lock = 1;
                if (mem_lock && mem_write && seen_lock) seen_unlock = 1;
                if (!mem_write && va[31:5] == 27'h1004800) nar_seen[va[4:2]] = 1;
                if (verbose && mem_write && va == 'h20080010)
                    $display("LED=%02h PC=%h after %0d instructions",mem_wdata[7:0],pc,instructions);
                if (GRAPHICS && mem_write && va=='h20080010) $fflush();
                if ((GPX && va[31:16]=='h3c00) || (SPX && va[31:25]==7'h1c)) begin
                    if (mem_write) graphics_writes=graphics_writes+1;
                    else graphics_reads=graphics_reads+1;
                    if (graphics_trace && (SPX || mem_write || va[15:0]!=6))
                        $display("%s %0d %h %b %h %h",SPX ? "SPX" : "GPX",steps,pc,mem_write,va,mem_write ? mem_wdata : mem_rdata);
                end
                if (GRAPHICS && va=='h20140000) $display("%s ROM PC=%h data=%h",SPX ? "SPGFX" : "8PLN ",pc,mem_rdata);
                if (mem_write && video_ram) video_writes = video_writes+1;
                if (!mem_write && va >= 'h20049800 && va <= 'h20049bfc &&
                    dut.opcode == 'h28) vector_reads = vector_reads+1;
                if (mem_write && va >= 'h200b0038 && va < 'h200b0100 && dut.opcode == 'hf0)
                    nv_patterns = nv_patterns+1;
                case (transfers)
                    0: check_bus(1,2,'h20080000,expected_psl);
                    1: check_bus(0,2,'h20080000,expected_psl);
                    2: check_bus(1,2,'h20080000,'h041f0300);
                    3: check_bus(1,2,'h20080010,'hffffff0f);
                    4: check_bus(1,1,'h200a0000,'h10);
                    5: check_bus(0,0,'h200a0000,0);
                    6: check_bus(1,1,'h200a0000,'h20);
                    7,9,11,13: check_bus(0,1,'h2004255a + 2*line_count,
                                           {16'b0,PARAMETERS[line_count*16 +: 16]});
                    8,10,12,14: begin
                        check_bus(1,1,'h200a0004,{16'b0,PARAMETERS[line_count*16 +: 16]});
                        line_count = line_count + 1;
                    end
                    15: check_bus(1,1,'h200f0000,'hc008);
                    16: check_bus(1,2,'h20084000,0);
                    17: check_bus(1,0,'h2008000c,0);
                    18: check_bus(1,0,'h20020000,0);
                    19,20: check_bus(transfers==20,1,'h200b003c,transfers==19 ? slot15 : slot15 & ~32'hfc);
                    21,22: check_bus(transfers==22,1,'h200b0038,transfers==21 ? slot14 : slot14 & ~32'h30);
                    23,24: check_bus(transfers==24,1,'h200b00a4,transfers==23 ? slot41 : slot41 & ~32'h100);
                    25,26: check_bus(1,1,'h200b0048+4*(transfers-25),'h3fc);
                    27: begin
                        check_bus(1,2,'h2008001e,0);
                        if (led !== 32'hffffff0f || lines !== PARAMETERS || cursor_command !== 16'hc008 ||
                            board.watch_chip.ram[18] !== 255 || board.watch_chip.ram[19] !== 255 ||
                            instructions != 49 || loops != 10 || writes != 9 || iprs[11:0] !== 12'h899)
                            $fatal(1,"startup sequence");
                    end
                    28: begin
                        check_bus(0,1,'h2008001e,mem_rdata);
                        if (^mem_rdata === 1'bx || mem_rdata < last_timer || mem_rdata > last_timer+1)
                            $fatal(1,"timer discontinuity");
                        last_timer = mem_rdata;
                    end
                    29: check_bus(0,2,'h20020000,{20'b0,4'hf,2'b01,SERIAL_CONSOLE,1'b1,GRAPHICS,MEMORY_CODE});
                    30: check_bus(0,2,'h200415eb+(RAM_MB-4),RAM_MB-4);
                    31+PAGE_TRANSFERS: check_bus(1,0,'h20080014,2);
                    32+PAGE_TRANSFERS,33+PAGE_TRANSFERS+WORDS: check_bus(0,2,'h200415e7,'haaaaaaaa);
                    default: if (transfers < 31+PAGE_TRANSFERS) check_page(transfers-31);
                    else if (transfers < SWEEPS)
                        check_bus(1,2,FIRST_PAGE+4*(transfers-33-PAGE_TRANSFERS),'haaaaaaaa);
                    else if (transfers < SWEEPS+12*WORDS) check_sweep(transfers-SWEEPS);
                    else if (transfers == SWEEPS+12*WORDS) begin
                        check_bus(1,0,'h20080010,'h1f);
                        if (dut.rf[7] !== PAGES*512 || dut.rf[10] !== FIRST_PAGE)
                            $fatal(1,"memory range");
                        $display("PASS %0d pages and %0d longwords, including both deferred reads",PAGES,WORDS);
                    end
                endcase
                // Count the variable-length polling sequence as one transaction.
                if (transfers!=28 || last_timer==51) transfers = transfers + 1;
            end
            steps = steps + 1;
            if (ipr_write) begin
                writes = writes + 1;
                iprs = {iprs[19:0],ipr};
                if (writes <= 9 && ipr_data !== (ipr == 13 ? 32'h40000 : 0)) $fatal(1,"IPR data");
            end
            events = events | {clear_buffers,clear_mmgt_td,clear_state54,map_jizj};
        end
    end

    initial begin
        if (GPX && SPX) $fatal(1,"slot one accepts only one graphics option");
        if (RAM_MB<4 || RAM_MB>32 || RAM_MB%4!=0 || RAM_MB==28)
            $fatal(1,"unsupported KA42-A RAM capacity %0d MiB",RAM_MB);
        if (GPX) begin
            fd=$fopen("build/ka42a/ka4xx_8pln.bin","rb");
            if (fd==0) $fatal(1,"missing GPX option ROM");
            count=$fread(gpx_rom,fd);
            $fclose(fd);
            if (count!=65536) $fatal(1,"short GPX option ROM");
        end
        if (SPX) begin
            fd=$fopen("build/ka42a/ka4xx_spx.bin","rb");
            if (fd==0) $fatal(1,"missing SPX option ROM");
            count=$fread(spx_rom,fd);
            $fclose(fd);
            if (count!=131072) $fatal(1,"short SPX option ROM");
        end
        graphics_trace=$test$plusargs("gpx_trace") || $test$plusargs("spx_trace");
        storage_present=$test$plusargs("rzrz");
        sectors=0;
        hdd_sectors=0;
        second_sectors=0;
        readonly_disk=$value$plusargs("ro_disk=%s",media_file);
        if (readonly_disk) begin
            if ($test$plusargs("hdd=") || $test$plusargs("disk="))
                $fatal(1,"read-only DKA0 conflicts with hdd or disk");
            hdd_sectors=ka42_open_readonly(media_file);
            if (hdd_sectors==0) $fatal(1,"expected a readable raw disk image");
        end else if ($value$plusargs("hdd=%s",media_file)) begin
            hdd_sectors=ka42_open(media_file);
            if (hdd_sectors==0) $fatal(1,"expected an unlocked writable raw hard disk image");
        end
        if ($value$plusargs("dka100=%s",media_file)) begin
            if (!readonly_disk || !storage_present) $fatal(1,"DKA100 requires a read-only DKA0");
            second_sectors=ka42_open_secondary(media_file);
            if (second_sectors==0) $fatal(1,"expected a separate unlocked writable DKA100 image");
        end
        if ($value$plusargs("disk=%s",media_file)) begin
            if (!storage_present) $fatal(1,"disk requires --rzrz");
            fd=$fopen(media_file,"rb");
            if (fd==0) $fatal(1,"cannot open disk image");
            count=$fread(media,fd);
            if (count==0 || count%512!=0 || $fgetc(fd)!=-1)
                $fatal(1,"expected a 512-byte sector image up to 4 MiB");
            $fclose(fd);
            sectors=count/512;
        end
        if (storage_present) begin
            fd=$fopen("build/ka42a/ka420_rzrz.bin","rb");
            if (fd==0) $fatal(1,"missing SCSI option ROM");
            count=$fread(storage_rom,fd);
            $fclose(fd);
            if (count!=131072) $fatal(1,"short SCSI option ROM");
        end
        boot_dka100=$test$plusargs("boot_dka100");
        // Let file_disk, writable and boot_secondary settle after media setup.
        #1;
        if (boot_dka100 && second_sectors==0) $fatal(1,"boot_dka100 requires dka100");
        if ((boot_dka100 || (writable && sectors!=0)) && !SERIAL_CONSOLE) $fatal(1,"two disks require serial boot");
        sent=0;
        installer_test=$test$plusargs("installer_test");
        write_test=$test$plusargs("write_test");
        readback_test=$test$plusargs("readback_test");
        halt_test=$test$plusargs("halt_test");
        autoboot_test=$test$plusargs("autoboot_test");
        reboot_test=$test$plusargs("reboot_test") || autoboot_test;
        if (GRAPHICS) setup_command="T 4\r";
        else setup_command="SET BOOT DKA0\r";
        setup_sent=0;
        warm_block=0; warm_root=0; warm_ffs=0;
        saw_halt=0;
        shell_command=halt_test ? "halt -q\r" : reboot_test ? "reboot -q\r" : write_test ?
            "mount -u -w / && echo KA42-persist > /ka42.test && sync && mount -u -r / && cat /ka42.test\r" :
            "cat /ka42.test\r";
        single_test=$test$plusargs("single_test") || write_test || readback_test || halt_test || reboot_test;
        login_test=$test$plusargs("login_test");
        if (login_test && (single_test || !SERIAL_CONSOLE || !writable || boot_secondary || installer_test))
            $fatal(1,"login_test requires serial and only a hard disk");
        if (single_test && (!SERIAL_CONSOLE || !writable || boot_secondary || installer_test))
            $fatal(1,"single_test requires serial and only a hard disk");
        serial_test=installer_test || $test$plusargs("serial_test");
        if (SERIAL_CONSOLE) begin
            if (!$value$plusargs("serial_path=%s",serial_path)) serial_path="build/cvax/serial-console.txt";
            serial_file=$fopen(serial_path,"wb");
            if (serial_file==0) $fatal(1,"serial capture");
        end
        kernel_test=$test$plusargs("kernel_test");
        boot_disk=$test$plusargs("boot_disk");
        keys=boot_disk || $test$plusargs("keys");
        lan_test = $test$plusargs("lan_test");
        mmu_test = $test$plusargs("mmu_test");
        extended = $value$plusargs("steps=%d",max_steps);
        if (mmu_test || lan_test) begin
            max_steps = 470000000;
            extended = 1;
        end
        if (!extended) max_steps = 150000000;
        fd = $fopen("build/ka42a/ka42a_orig.bin","rb");
        if (fd == 0) $fatal(1,"missing KA42-A ROM");
        count = $fread(rom,fd);
        $fclose(fd);
        if (count != 262144) $fatal(1,"short KA42-A ROM");
        // Exercise every MAPEN / PSL case, including corrupted old modes.
        for (mode=0; mode<(extended ? 1 : 16); mode=mode+1) begin
            verbose = mode==0;
            // Check the previous run's battery RAM after a CPU reset.
            slot14 = {22'b0,board.watch_chip.ram[14],2'b0};
            slot15 = {22'b0,board.watch_chip.ram[15],2'b0};
            slot41 = {22'b0,board.watch_chip.ram[41],2'b0};
            reset=1; hold=0; ready=0;
            tick();
            initial_psl = mode==0 ? 0 : ((mode & 7)<<24) | 32'h00120005;
            if (mode!=0) begin
                dut.rf[43] = initial_psl;
                dut.rf[15] = 32'h12345678;
                dut.rf[14] = 32'hcccc0000;
                dut.rf[20] = 32'hdddd0000;
                dut.mapen = mode[3];
            end
            dut.rf[32] = '1;
            dut.rf[31] = '1;
            dut.rf[23] = '1;
            reset=0;
            #1;
            if (upc !== 0) $fatal(1,"reset vector");
            for (n=0;n<40 && !request;n=n+1) begin
                if (unsupported !== 0) $fatal(1,"stopped at %h %h",upc,mib);
                if (mode==1) begin
                    held_pc=upc;
                    held_top=dut.sequencer.top;
                    hold=1;
                    tick();
                    if (upc !== held_pc || dut.sequencer.top !== held_top || retired !== 0 ||
                        ipr_write || clear_buffers || clear_mmgt_td || clear_state54 || map_jizj)
                        $fatal(1,"side effect while held");
                    hold=0;
                    #1;
                end
                tick();
            end
            expected_psl = initial_psl | 32'h300 | (mode[3] ? 32'h8000 : 0) |
                           (mode[2:0]>4 ? 32'h4000 : 0);
            // ICCS, HSIR, MSER.CLEAR, CADR twice, then MAPEN.
            if (steps != 25 + mode[3] || upc !== 11'h182 || request !== 1 ||
                pc !== 32'h20040000 || viba !== pc || psl !== 32'h041f0000 ||
                prefetch !== 1 || mapen !== 0 || dut.sequencer.top !== 0 ||
                dut.rf[31] !== 0 || dut.rf[23] !== 32'h04000000 ||
                savepc !== (mode==0 ? 0 : 32'h12345678) || savepsl !== expected_psl ||
                writes != 6 || iprs !== 24'h86199d || events !== 4'hf)
                $fatal(1,"console mode=%x upc=%h step=%d pc=%h psl=%h saved=%h writes=%h events=%h",
                       mode,upc,steps,pc,psl,savepsl,iprs,events);
            if (mode!=0 && mode[2:0]<=4 && dut.rf[16+(mode & 7)] !== 32'hcccc0000)
                $fatal(1,"wrong saved stack");
            if (sp !== (mode==0 ? 0 : mode[2:0]==4 ? 32'hcccc0000 : 32'hdddd0000))
                $fatal(1,"wrong SP");
            if (verbose && (steps < 350 || (steps > 1015135 && steps < 1015170))) $display("POWERUP complete after %0d microwords, first fetch %h",steps,pc);
            repeat (2) begin
                tick();
                if (upc !== 11'h7fe || pc !== 32'h20040000) $fatal(1,"dry PFQ");
            end
            if ({instruction[23:0],pc} !== {24'h00c831,32'h20040000}) $fatal(1,"unexpected BRW");
            ready=1;
            tick();
            if (upc !== 11'h192 || pc !== 32'h20040003) $fatal(1,"BRW dispatch");
            tick();
            if (pc !== 32'h200400cb || viba !== pc) $fatal(1,"BRW target %h",pc);
            tick();
            if (instruction[39:0] !== 40'h00009f2bdb || request !== 1) $fatal(1,"MFPR fetch");
            for (n=0;n<max_steps && !(GRAPHICS && graphics_prompts>=3) && !(login_test && login_done) && !(single_test && single_done) && !(serial_test && serial_done) && !(kernel_test && kernel_done) && !(lan_test && lan_done) && !(mmu_test && mmu_done) && (mode==0 ? (extended || pc != 32'h20040e23 || !request || dut.load_id || !dut.iid) : transfers < 28) && !unsupported && !(mem_valid && !mem_ready && !buffer_wait);n=n+1) begin
                if (lan_test && dut.fp_first && dut.fp_done && dut.retired) begin
                    if (dut.backup_pc==32'h2004e9cb) fp_end=1;
                    fp_count=fp_count+1;
                    if (dut.fp_acb) fp_loops=fp_loops+1;
                end
                if (saw_shell && upc==11'h337 && retired) begin
                    saw_halt=1;
                    $display("HALT at PC=%h PSL=%h",pc,psl);
                end
                if (SERIAL_CONSOLE && (boot_disk || GRAPHICS) && question_cycle>=0) begin
                    // Cancel the device question before sending console commands.
                    rx_valid=steps>question_cycle+20000;
                    rx_data=8'h03;
                    #1;
                    if (rx_valid && rx_accept) question_cycle=-1;
                end else if ((autoboot_test || GRAPHICS) && setup_sent<setup_command.len()) begin
                    rx_valid=prompt_cycle>=0 && steps>prompt_cycle+20000*(1+longint'(setup_sent));
                    if (rx_valid) begin
                        rx_data=setup_command[setup_sent];
                        #1;
                        if (rx_accept) begin
                            setup_sent=setup_sent+1;
                            if (setup_sent==setup_command.len()) prompt_cycle=-1;
                        end
                    end
                end else if (GRAPHICS) begin
                    rx_valid=0;
                end else if (SERIAL_CONSOLE && boot_disk && mode==0) begin
                    rx_valid=prompt_cycle>=0 && sent<command_len && steps>prompt_cycle+20000*(1+longint'(sent));
                    if (installer_test && sent==command_len && language_cycle>=0 && steps>language_cycle+3000000)
                        rx_valid=1;
                    if (single_test && sent==command_len && shell_cycle>=0 && steps>shell_cycle+3000000)
                        rx_valid=1;
                    if (saw_shell && command_cycle<0) command_cycle=steps;
                    if (command_cycle>=0 && sent<10+shell_command.len() &&
                        steps>command_cycle+100000*(longint'(sent)-9)) rx_valid=1;
                    if (rx_valid) begin
                        rx_data=sent>=10 ? shell_command[sent-10] :
                                sent==command_len ? 8'h0d :
                                single_test ? BOOT_SINGLE[sent*8+:8] :
                                boot_secondary ? BOOT_SECOND[sent*8+:8] : BOOT_COMMAND[sent*8+:8];
                        #1;
                        if (rx_accept) sent=sent+1;
                    end
                end else if (keys && mode==0) begin
                    if (n==480000000) $display("keyboard lines %h ready %b",lines,rx_accept);
                    scheduled = sent < 4 ? 480000000 + 200000*sent :
                                           490000000 + 200000*(longint'(sent)-4);
                    if (n>=scheduled && sent<(boot_disk ? 18 : 4)) begin
                        rx_data=sent[0] ? 8'hb3 : KEY_CODES[(sent/2)*8 +: 8];
                        rx_valid=1;
                        #1;
                        if (rx_accept) begin
                            $display("LK201 %h at cycle %0d",rx_data,n);
                            sent=sent+1;
                        end
                    end else rx_valid=0;
                end
                if (verbose && mem_valid && (steps < 350 || (steps > 1015135 && steps < 1015170)))
                    $display("bus %s %h data=%h",mem_write ? "write" : " read",va,
                             mem_write ? mem_wdata : mem_rdata);
                if (mode==2 && mem_valid) begin
                    hold=1;
                    tick();
                    if (mem_valid !== 0 || retired !== 0) $fatal(1,"held transfer");
                    hold=0;
                    #1;
                end
                tick();
            end
            if (mode==0)
                $display("PC=%h uPC=%h VA=%h opcode=%h steps=%0d issued=%0d transfers=%0d TX=%0d RX=%0d REI=%0d vectors=%0d NVR=%0d VRAM=%0d",
                         pc,upc,va,instruction[7:0],steps,instructions,transfers,
                         tx_irqs,rx_irqs,returns,vector_reads,nv_patterns,video_writes);
            if (extended && mode==0) begin
                if ($test$plusargs("frame")) frame($test$plusargs("menu"));
                if (SERIAL_CONSOLE) $fclose(serial_file);
                if (GRAPHICS) begin
                    if (!graphics_power_ok || !graphics_repeat_ok || !graphics_ok || graphics_prompts!=3 || unsupported || graphics_reads==0 || graphics_writes==0)
                        $fatal(1,"%s TEST 4 PC=%h VA=%h reads=%0d writes=%0d prompts=%0d",SPX ? "SPGFX" : "8PLN ",pc,va,graphics_reads,graphics_writes,graphics_prompts);
                    $display("PASS %s TEST 4 and TEST 50, %0d reads and %0d writes",SPX ? "SPGFX" : "8PLN ",graphics_reads,graphics_writes);
                end else if (login_test) begin
                    if (!login_done || unsupported || !saw_block_zero || sent!=7)
                        $fatal(1,"multi-user boot PC=%h uPC=%h PSL=%h SP=%h VA=%h",pc,upc,psl,sp,dut.va_base);
                    $display("PASS NetBSD/vax multi-user login from DKA0");
                end else if (single_test) begin
                    if (!single_done || !saw_block_zero || unsupported ||
                        sent!=10+((write_test || readback_test || halt_test || reboot_test) ? shell_command.len() : 0) ||
                        (write_test && written_sectors==0))
                        $fatal(1,"hard disk boot PC=%h VA=%h sd0a=%b FFS=%b user=%b shell=%b",
                               pc,va,saw_root,saw_ffs,saw_user,saw_shell);
                    $display("PASS NetBSD/vax sd0a, FFS and single-user shell");
                    if (autoboot_test) $display("PASS automatic reboot from DKA0 and second FFS mount");
                    else if (halt_test || reboot_test) $display("PASS HALT returned to the KA42-A console");
                    if (write_test) $display("PASS FFS write, sync, read-only remount and readback, %d sectors written",written_sectors);
                    if (readback_test) $display("PASS KA42-persist survived a cold restart");
                end else if (serial_test) begin
                    if (!serial_done || !saw_block_zero || disk_bytes<3800000 ||
                        clock_vectors<500 || sent!=command_len+32'(installer_test) || unsupported)
                        $fatal(1,"serial boot PC=%h VA=%h DKA0 bytes=%0d",pc,va,disk_bytes);
                    if (installer_test) $display("PASS NetBSD/vax md0a, user mode and sysinst main menu after Enter");
                    $display("PASS NetBSD/vax INSTALL, KA420 and two SCSI buses on DZ line 3");
                end else if (kernel_test) begin
                    if (!kernel_done || unsupported || !saw_block_zero || disk_bytes<3800000 ||
                        clock_vectors<500 || sent!=18)
                        $fatal(1,"NetBSD kernel PC=%h VA=%h disk bytes=%0d",pc,va,disk_bytes);
                    $display("PASS NetBSD/vax kernel after EMUL, %0d DKA0 bytes",disk_bytes);
                end else if (lan_test) begin
                    if (!memory_ok) $fatal(1,"TEST B failed");
                    if (!lan_done || unsupported || !seen_unlock || seen_fp_handler==CFPA ||
                        nar_seen !== 8'hff || led[7:0] !== 8'h6e ||
                        board.lance.csr1 !== 16'h0200 || board.lance.csr2 !== 1)
                        $fatal(1,"incomplete LANCE setup lock=%b fp=%b nar=%h",seen_unlock,seen_fp_handler,nar_seen);
                    if (CFPA) begin
                        if (!fp_end || fp_count<248 || fp_loops<20)
                            $fatal(1,"TEST 9 incomplete: %d results, %d loops",fp_count,fp_loops);
                        $display("PASS KA42-A TEST 9 through final TSTF: %0d FP results, %0d loops before LANCE setup",fp_count,fp_loops);
                    end else $display("PASS KA42-A interlocks, absent CFPA handler, address ROM and LANCE setup");
                end else if (mmu_test) begin
                    if (!mmu_done || unsupported || !saw_mapped_fetch || !saw_split || !saw_acv)
                        $fatal(1,"incomplete MMU path fetch=%b split=%b ACV=%b CHMK=%b handler=%b",
                               saw_mapped_fetch,saw_split,saw_acv,saw_chmk,saw_handler);
                    $display("PASS KA42-A mapped fetch, split write, access violation and CHMK return");
                end else $display("Exploratory run ended, unsupported=%b bus_wait=%b",unsupported,mem_valid && !mem_ready);
                $display("MAPEN=%b fetch=%h P0LR=%h SLR=%h bus_data=%h",mapen,fetch_address,dut.p0lr,dut.slr,mem_rdata);
                $display("Page table reads=%0d",page_reads);
            end else if (unsupported !== 0 || n == max_steps || !saw_branch || line_count != 4 ||
                !saw_reset || !saw_clear || !saw_zap || halt_code !== 32'h041f0300)
                $fatal(1,"startup mode=%d PC=%h uPC=%h transfers=%d",mode,pc,upc,transfers);
            else if (mode==0) begin
                if (pc !== 32'h20040e23 || last_timer != 51 || vector_reads != 256 ||
                    tx_irqs < 4 || rx_irqs < 4 || returns < tx_irqs+rx_irqs ||
                    nv_patterns < 16 || video_writes < 65536)
                    $fatal(1,"incomplete diagnostics");
            end else if (transfers != 28 || interrupt_mask !== 0 || p1lr !== 0)
                $fatal(1,"short startup");
        end
        if (extended) $finish;
        else $display("PASS 16 startup paths, MFPR SAVPSL, CMPZV, LEDs, DZ lines, cursor, I/O reset and NVRAM");

        // Test negative displacements only after all original-firmware runs.
        reset=1;
        tick();
        reset=0;
        rom[0]=8'h11; rom[1]=8'hfe;
        for (n=0;n<30 && !request;n=n+1) tick();
        tick();
        tick();
        if (pc !== 32'h20040000 || upc !== 11'h328) $fatal(1,"negative BRB");
        tick();
        rom[0]=8'h31; rom[1]=8'hfd; rom[2]=8'hff;
        tick();
        tick();
        if (pc !== 32'h20040000 || upc !== 11'h328) $fatal(1,"negative BRW");
        $finish;
    end
endmodule
