`timescale 1ns/1ps
module cvax_powerup_tb;
    reg clk = 0, reset = 1, hold = 0, ready = 0;
    reg [7:0] rom [0:262143];
    wire [47:0] instruction;
    wire [31:0] mem_rdata, mem_wdata, va;
    wire mem_valid, mem_ready, mem_write;
    wire [1:0] mem_size;
    wire [31:0] halt_code, led, p1lr;
    wire zap_tb;
    wire io_ready, dz_clear, io_reset;
    wire [31:0] io_data;
    wire [15:0] cursor_command;
    wire [7:0] interrupt_mask;
    wire [63:0] lines;
    ka42a_io board(clk,reset,mem_valid,mem_write,va,mem_wdata,mem_size,
                   io_ready,io_data,halt_code,led,cursor_command,lines,dz_clear,io_reset,interrupt_mask);
    wire rom_read = !mem_write && va[31:18] == 14'h801 && mem_size <= 2;
    // Byte-addressed 16 MiB main memory for unaligned firmware accesses.
    reg [7:0] ram [0:16777215];
    wire ram_sel = va[31:24] == 0;
    wire [31:0] ram_data = {mem_size == 2 ? {ram[va+3],ram[va+2]} : 16'b0,
                            mem_size >= 1 ? ram[va+1] : 8'b0,ram[va]};
    always @(posedge clk) begin
        if (mem_valid && ram_sel && mem_write) begin
            ram[va] <= mem_wdata[7:0];
            if (mem_size >= 1) ram[va+1] <= mem_wdata[15:8];
            if (mem_size == 2) begin
                ram[va+2] <= mem_wdata[23:16];
                ram[va+3] <= mem_wdata[31:24];
            end
        end
    end
    assign mem_ready = io_ready || rom_read || ram_sel;
    assign mem_rdata = ram_sel ? ram_data : rom_read ? (mem_size == 2 ?
        {rom[va[17:0]+3],rom[va[17:0]+2],rom[va[17:0]+1],rom[va[17:0]]} :
        {16'b0,mem_size == 1 ? rom[va[17:0]+1] : 8'b0,rom[va[17:0]]}) : io_data;
    wire [31:0] pc, psl, sp, savepc, savepsl, viba, ipr_data;
    wire [10:0] upc;
    wire [40:0] mib;
    wire [3:0] ipr;
    wire request, unsupported, retired, mapen, prefetch, clear_buffers,
         clear_mmgt_td, clear_state54, map_jizj, ipr_write;
    cvax_powerup dut(.*);
    integer fd, count, n, mode, writes, steps, transfers, loops, line_count, instructions;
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
    localparam FIRST_PAGE = 32'hfa3e00, PAGE_TRANSFERS = 737*45;
    integer last_timer;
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
    assign instruction = pc >= 'h20040000 && pc <= 'h2007fffa ?
                         {rom[pc[17:0]+5],rom[pc[17:0]+4],rom[pc[17:0]+3],rom[pc[17:0]+2],rom[pc[17:0]+1],rom[pc[17:0]]} : 48'b0;
    task tick;
        begin
            #5 clk = 1;
            #5 clk = 0;
        end
    endtask
    always @(posedge clk) begin
        if (reset) begin
            writes = 0;
            iprs = 0;
            events = 0;
            steps = 0;
            instructions = 0;
            transfers = 0;
            last_timer = 0;
            loops = 0;
            line_count = 0;
            saw_reset = 0;
            saw_zap = 0;
            saw_clear = 0;
            saw_branch = 0;
        end else if (retired) begin
            if (verbose && (steps < 350 || pc >= 32'h200403d4 && pc < 32'h200403f5)) $display("%2d uPC=%03h MIB=%011h PC=%08h PSL=%08h",steps,upc,mib,pc,psl);
            if (request && ready && dut.iid && !dut.load_id && !dut.bad_decode) begin
                if (verbose && (steps < 350 || pc >= 32'h200403d4 && pc < 32'h200403f5)) $display("IID %0d PC=%h opcode=%h",instructions+1,pc,instruction[7:0]);
                instructions = instructions + 1;
            end
            if (zap_tb) saw_zap = 1;
            if (io_reset) saw_reset = 1;
            if (dz_clear) saw_clear = 1;
            if (upc == 11'h504) loops = loops + 1;
            if (upc == 11'h100 && pc == 32'h200400e0 && psl[3:0] == 4) saw_branch = 1;
            if (mem_valid && mem_ready) begin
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
                    19,20: check_bus(transfers==20,1,'h200b003c,0);
                    21,22: check_bus(transfers==22,1,'h200b0038,0);
                    23,24: check_bus(transfers==24,1,'h200b00a4,0);
                    25,26: check_bus(1,1,'h200b0048+4*(transfers-25),'h3fc);
                    27: begin
                        check_bus(1,2,'h2008001e,0);
                        if (instructions != 49 || loops != 10 || writes != 9 || iprs[11:0] !== 12'h899)
                            $fatal(1,"startup sequence");
                    end
                    85: check_bus(0,2,'h20020000,'hf53);
                    86: check_bus(0,2,'h200415f7,12);
                    87+PAGE_TRANSFERS: check_bus(1,0,'h20080014,2);
                    88+PAGE_TRANSFERS,89+PAGE_TRANSFERS+94336: check_bus(0,2,'h200415e7,'haaaaaaaa);
                    default: if (transfers < 85) begin
                        check_bus(0,1,'h2008001e,mem_rdata);
                        if (^mem_rdata === 1'bx || mem_rdata < last_timer || mem_rdata > last_timer+1)
                            $fatal(1,"timer discontinuity");
                        last_timer = mem_rdata;
                    end else if (transfers < 87+PAGE_TRANSFERS) check_page(transfers-87);
                    else check_bus(1,2,FIRST_PAGE+4*(transfers-89-PAGE_TRANSFERS),'haaaaaaaa);
                endcase
                transfers = transfers + 1;
            end
            steps = steps + 1;
            if (ipr_write) begin
                writes = writes + 1;
                iprs = {iprs[19:0],ipr};
                if (ipr_data !== (ipr == 13 ? 32'h40000 : 0)) $fatal(1,"IPR data");
            end
            events = events | {clear_buffers,clear_mmgt_td,clear_state54,map_jizj};
        end
    end

    initial begin
        fd = $fopen("build/ka42a/ka42a_orig.bin","rb");
        if (!fd) $fatal(1,"missing KA42-A ROM");
        count = $fread(rom,fd);
        $fclose(fd);
        if (count != 262144) $fatal(1,"short KA42-A ROM");
        // Exercise every MAPEN / PSL case, including corrupted old modes.
        for (mode=0; mode<16; mode=mode+1) begin
            verbose = mode==0;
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
            if (mode!=0 && mode[2:0]<=4 && dut.rf[16+mode[2:0]] !== 32'hcccc0000)
                $fatal(1,"wrong saved stack");
            if (sp !== (mode==0 ? 0 : mode[2:0]==4 ? 32'hcccc0000 : 32'hdddd0000))
                $fatal(1,"wrong SP");
            if (verbose && (steps < 350 || pc >= 32'h200403d4 && pc < 32'h200403f5)) $display("POWERUP complete after %0d microwords, first fetch %h",steps,pc);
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
            for (n=0;n<1200000 && (mode==0 || transfers < 28) && !unsupported && !(mem_valid && !mem_ready);n=n+1) begin
                if (verbose && mem_valid && (steps < 350 || pc >= 32'h200403d4 && pc < 32'h200403f5))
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
            if (unsupported !== (mode==0) || n == 1200000 || !saw_branch || line_count != 4 ||
                !saw_reset || !saw_clear || !saw_zap || lines !== PARAMETERS ||
                led !== 32'hffffff0f || cursor_command !== 16'hc008 ||
                halt_code !== 32'h041f0300 || interrupt_mask !== 0 || p1lr !== 0 ||
                board.watch_chip.ram[18] !== 255 || board.watch_chip.ram[19] !== 255)
                $fatal(1,"startup mode=%d PC=%h uPC=%h transfers=%d",mode,pc,upc,transfers);
            if (mode==0) begin
                if (pc !== 32'h20040408 || upc !== 11'h7fe || instructions != 230194 || last_timer != 51 || transfers != 90+PAGE_TRANSFERS+94336 ||
                    dut.rf[7] !== 'h5c200 || dut.rf[10] !== FIRST_PAGE)
                    $fatal(1,"memory check PC=%h transfers=%d",pc,transfers);
                $display("PASS 737 pages and 94336 longword fills, %0d microwords, %0d instructions issued, PC=%h",steps,instructions,pc);
            end else if (transfers != 28) $fatal(1,"short startup");
        end
        $display("PASS 16 startup paths, MFPR SAVPSL, CMPZV, LEDs, DZ lines, cursor, I/O reset and NVRAM");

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
