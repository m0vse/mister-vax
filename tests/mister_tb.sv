// Clock and HPS boundary models. Everything inside emu is production RTL.
module pll(input wire refclk,rst, output wire outclk_0,outclk_1,locked);
    assign outclk_1=refclk;
    assign outclk_0=refclk;
    assign locked=!rst;
endmodule
module hps_io #(parameter CONF_STR="",VDNUM=5,WIDE=0,BLKSZ=2)(
    input wire clk_sys,ioctl_wait,
    input wire [15:0] status_menumask,
    inout wire [45:0] HPS_BUS,
    output wire [1:0] buttons,
    output reg [64:0] RTC=0,
    output reg [127:0] status=0,
    output reg [10:0] ps2_key=0,
    output reg [VDNUM-1:0] img_mounted=0,
    output reg [63:0] img_size=0,
    output reg img_readonly=0,
    input wire [31:0] sd_lba[VDNUM],
    input wire [5:0] sd_blk_cnt[VDNUM],
    input wire [VDNUM-1:0] sd_rd,sd_wr,
    output wire [VDNUM-1:0] sd_ack,
    output wire sd_buff_wr,
    output wire [7:0] sd_buff_dout,
    input wire [7:0] sd_buff_din[VDNUM],
    output wire [13:0] sd_buff_addr
);
    // First complete HPS packet, then a later update after CPU reset.
    initial if($test$plusargs("rtc")) begin
        repeat(8) @(negedge clk_sys);
        RTC=65'h1_4000_261227_125725;
        repeat(256) @(negedge clk_sys);
        RTC=65'h0_4005_270101_000000;
    end
    reg mgl_reset=0;
    assign buttons={mgl_reset,1'b0};
    // Model the registered HPS status output. Do not drive an output port
    // hierarchically from the test coroutine.
    reg [10:0] key_event=0;
    always @(posedge clk_sys) ps2_key<=key_event;
    reg [127:0] requested=0;
    always @(posedge clk_sys) status<=requested;
    reg [7:0] tape[0:262143];
    integer sectors=0;
    reg [8:0] block_no,offset=0;
    reg sending=0;
    string path;
    integer fd;
    bit loaded=0;
    initial if($value$plusargs("tape=%s",path)) begin
        fd=$fopen(path,"rb");
        if(!fd || $fread(tape,fd)!=262144 || $fgetc(fd)!=-1) $fatal(1,"CON03 image size");
        $fclose(fd);
        loaded=1;
    end
    integer disk=0,reads=0,kit=0,kit_reads=0;
    reg kit_active=0;
    string kit_path;
    // +iso is the single-image date probe. +cdkit keeps a separate
    // writable RD54 overlay in slot 1 and uses slot 4 for +kit.
    wire cdkit=$test$plusargs("cdkit");
    wire bootcd=$test$plusargs("bootcd");
    wire [2:0] kit_unit=cdkit ? 4 : 2;
    integer kit_bytes=0;
    initial if($value$plusargs("kit=%s",kit_path)) begin
        kit=$fopen(kit_path,"rb");
        if(!kit || $fseek(kit,0,2)!=0) $fatal(1,"kit seek");
        kit_bytes=$ftell(kit);
        if($test$plusargs("cdkit")) begin
            if(VDNUM<5 || kit_bytes<=0 || kit_bytes%2048!=0) $fatal(1,"invalid CD kit");
        end else if(kit_bytes!=159334400)
            $fatal(1,"expected raw RD54 distribution kit for DUA1");
    end
    reg [7:0] sector[0:511];
    reg disk_active=0;
    // The installed-system regression may modify the guest filesystem.
    // Retain those sectors only in this simulation. The host file stays rb.
    reg [4095:0] overlay[int unsigned];
    reg [4095:0] transfer;
    reg receiving=0, sample_byte=0;
    reg [31:0] write_lba;
    integer writes=0, readbacks=0;
    wire writable=$test$plusargs("login") || kit!=0;
    wire dbboot=$test$plusargs("dbboot");
    wire iso=$test$plusargs("iso");
    wire [2:0] unit_no=iso ? 4 : dbboot ? 3 : 1;
    wire [2:0] boot_unit=bootcd ? kit_unit : unit_no;
    wire boot_dua1=iso || bootcd;
    wire [31:0] boot_reads=bootcd ? kit_reads : reads;
    integer iso_bytes=0;
    wire [31:0] blocks=iso ? iso_bytes/512 : dbboot ? 340670 : 311200;
    string disk_path;
    initial if($value$plusargs("disk=%s",disk_path)) begin
        disk=$fopen(disk_path,"rb");
        if(!disk || $fseek(disk,0,2)!=0) $fatal(1,"disk seek");
        if($test$plusargs("iso")) begin
            iso_bytes=$ftell(disk);
            if(VDNUM<5 || iso_bytes<=0 || iso_bytes%2048!=0) $fatal(1,"invalid CD image");
        end else if($ftell(disk)!=($test$plusargs("dbboot") ? 174423040 : 159334400))
            $fatal(1,"expected raw RP06 for DB or RD54 for DU");
    end
    reg label_pending=0,label_transfer=0;
    wire mba_test=$test$plusargs("mba");
    assign sd_ack={(iso && disk_active) || (cdkit && kit_active),(mba_test && sending && !label_transfer) || (dbboot && disk_active),
                   !cdkit && kit_active, !iso && !dbboot && disk_active && !kit_active,
                   (!mba_test || label_transfer) && sending && !disk_active};
    assign sd_buff_wr=sending && !receiving;
    // MOVL #9,R5 followed by HALT at the beginning of DBA0 sector 0.
    assign sd_buff_dout=mba_test ? (offset==0 ? 8'hd0 : offset==1 ? 8'h09 :
                                  offset==2 ? 8'h55 : 8'h00) : disk_active ? sector[offset] : tape[{block_no,offset}];
    reg write_tail=0;
    assign sd_buff_addr=write_tail ? 14'd512 : {5'b0,offset};
    // CON03 directory, PCSLOD, PCS750, BOOT58, DUABOO.CMD and VMB.
    wire [31:0] expected_lba=sectors<4 ? 6+sectors :
        sectors<43 ? 174+sectors-4 : sectors<47 ? 6+sectors-43 :
        sectors<69 ? 152+sectors-47 : sectors==69 ? 0 :
        sectors<93 ? 10+sectors-70 :
        dbboot ? (sectors<95 ? 6+sectors-93 : sectors==95 ? 82 :
                  sectors<100 ? 6+sectors-96 : 215+sectors-100) :
        sectors<97 ? 6+sectors-93 :
        $test$plusargs("ultrix") ? 215+sectors-97 :
        sectors==97 ? 272 : sectors<102 ? 6+sectors-98 : 215+sectors-102;
    // The UI reads the directory on insertion, independently of guest DD requests.
    always @(posedge clk_sys)
        if(img_mounted[0]) label_pending<=img_size==262144;
        else if(label_pending && !sending && sd_rd[0]) label_pending<=0;
    always @(posedge clk_sys) if(label_pending && !sending && sd_rd[0]) begin
        if(sd_lba[0]!=6 || sd_blk_cnt[0]!=0) $fatal(1,"label directory");
        block_no<=6;
        sending<=1;
        label_transfer<=1;
        offset<=0;
    end else if(label_transfer) begin
        offset<=offset+1'b1;
        if(&offset) begin sending<=0;label_transfer<=0;end
    end else if(mba_test) begin
        if(|sd_wr || |sd_rd[2:0]) $fatal(1,"wrong DMA device");
        if(sending) begin
            offset<=offset+1'b1;
            if(&offset) sending<=0;
        end else if(sd_rd[3]) begin
            if(sd_lba[3]!=0 || sd_blk_cnt[3]!=0 || sectors!=0) $fatal(1,"DBA0 sector");
            sending<=1; sectors<=sectors+1;
        end
    end else if(loaded || kit!=0) begin
        if(iso && (|sd_wr || sd_rd[1])) $fatal(1,"unexpected ISO write or DUA0 read");
        if(sd_wr[dbboot ? 1 : 3] || sd_rd[dbboot ? 1 : 3])
            $fatal(1,"unexpected disk controller");
        if(sd_wr[0] || sd_wr[2] || sd_wr[4] || (sd_rd[2] && (!kit || cdkit)) ||
           (sd_rd[4] && !iso && (!kit || !cdkit)) || (sd_wr[unit_no] && !writable))
            $fatal(1,"unexpected write or DUA1 request");
        if(sd_rd[kit_unit] && (sd_rd[unit_no] || sd_wr[unit_no]))
            $fatal(1,"simultaneous MSCP transfers");
        if(write_tail) begin
            write_tail<=0;
            disk_active<=0;
        end else if(receiving) begin
            // The core has a registered RAM port. Sample on the second
            // clock at each address and drop ACK after all 512 bytes.
            sample_byte<=!sample_byte;
            if(sample_byte) begin
                transfer[8*offset+:8]=sd_buff_din[unit_no];
                offset<=offset+1'd1;
                if(&offset) begin
                    overlay[write_lba]=transfer;
                    writes<=writes+1;
                    receiving<=0;
                    write_tail<=1;
                end
            end
        end else if(sending) begin
            offset<=offset+1'd1;
            if(&offset) begin sending<=0;disk_active<=0;kit_active<=0;end
        end else if(sd_wr[unit_no]) begin
            if(!disk || sd_lba[unit_no]>=blocks || sd_blk_cnt[unit_no]!=0 || |sd_rd)
                $fatal(1,"invalid disk write LBN %h",sd_lba[unit_no]);
            write_lba<=sd_lba[unit_no];
            receiving<=1;
            disk_active<=1;
        end else if(sd_rd[kit_unit]) begin
            if(sd_lba[kit_unit]>=kit_bytes/512 || sd_blk_cnt[kit_unit]!=0 ||
               $fseek(kit,sd_lba[kit_unit]*512,0)!=0 || $fread(sector,kit)!=512)
                $fatal(1,"invalid kit read LBN %h",sd_lba[kit_unit]);
            kit_reads<=kit_reads+1;
            sending<=1;
            disk_active<=1;
            kit_active<=1;
        end else if(sd_rd[unit_no]) begin
            if(!disk || sd_lba[unit_no]>=blocks || sd_blk_cnt[unit_no]!=0)
                $fatal(1,"invalid disk read LBN %h",sd_lba[unit_no]);
            if(overlay.exists(sd_lba[unit_no])) begin
                for(integer i=0;i<512;i=i+1) sector[i]=overlay[sd_lba[unit_no]][8*i+:8];
                readbacks<=readbacks+1;
            end else if($fseek(disk,sd_lba[unit_no]*512,0)!=0 || $fread(sector,disk)!=512)
                $fatal(1,"short disk read LBN %h",sd_lba[unit_no]);
            reads<=reads+1;
            sending<=1;
            disk_active<=1;
        end else if(sd_rd[0]) begin
            if(sd_blk_cnt[0]!==0 || sd_lba[0]>511 ||
               (!$test$plusargs("eckal") && !$test$plusargs("eckaa") && (sd_lba[0]!==expected_lba || sectors>=(dbboot ? 157 : $test$plusargs("ultrix") ? 154 : 159))))
                $fatal(1,"CON03 request %d LBA %d expected %d",sectors,sd_lba[0],expected_lba);
            block_no<=sd_lba[0][8:0];
            sending<=1;
            sectors<=sectors+1;
            if(!$test$plusargs("eckal") && !$test$plusargs("eckaa") && (sectors==0 || sectors==43 || sectors==69 || sectors==97 || sectors==102))
                $display("CON03 sector %d LBA %d",sectors,sd_lba[0]);
        end
    end
endmodule
module mister_tb;
    reg clk=0,reset=1,rx=1;
    initial if($test$plusargs("rtc")) begin
        repeat(512) @(negedge clk);
        if(dut.machine.cpu.toy.scratch[31:0]!==32'hca9c4bc1)
            $fatal(1,"RTC packet did not reach UBI scratchpad");
        $display("PASS HPS RTC packet through MiSTer wrapper to UBI");
    end
    always #1 clk=~clk;
    longint cycle=0;
`ifdef KA750_RDM
    integer npr_writes=0;
    always @(posedge clk) if(dut.machine.uet_turn && dut.machine.uet_write &&
        (dut.machine.bus_done || dut.machine.bus_fault)) npr_writes<=npr_writes+1;
    wire full_di=$test$plusargs("full_di");
    wire surveying=$test$plusargs("dpm_survey");
    integer wh_reads=0;
    bit check_wh_order=1;
    bit clock_span_seen=0,initial_checks_done=0;
    integer patch_writes=0;
    bit pattern_written=0,pattern_read=0;
    always @(posedge clk) if($test$plusargs("eckaa")) begin
        if(recent[143:0]=="01,02,03,04,05,06,") clock_span_seen<=1;
        if(!initial_checks_done && dut.machine.pcs.store && dut.machine.pcs.select_flag) begin
            if(dut.machine.pcs.address!==32'hf00000+patch_writes*4 ||
               !dut.machine.pcs.write_data[0]) $fatal(1,"PCS flag %d",patch_writes);
            patch_writes<=patch_writes+1;
        end
        if(dut.machine.pcs.store && dut.machine.pcs.address=='hf08000 &&
           dut.machine.pcs.write_data=='haaaaa) pattern_written<=1;
        if(pattern_written && dut.machine.execute && dut.machine.micro_commit &&
           dut.machine.wbus=='haaaaa && dut.machine.diagnostic_word[68:64]=='h12)
            pattern_read<=1;
        if(!surveying && (recent[47:0]=="?ERROR" || recent[31:0]=="HUNG" || recent[31:0]=="STOP"))
            $fatal(1,"ECKAA reported a failure");
        // The WBUS sweep uses successive longword reads. Later tests
        // also address single bytes of WH independently.
        if(check_wh_order && dut.machine.rdm.rd && dut.machine.rdm.addr[15:2]==14'h3e0c) begin
            if(dut.machine.rdm.addr[1:0]!==wh_reads[1:0]) $fatal(1,"WH byte order");
            wh_reads<=wh_reads+1;
        end
    end
`endif
    integer beats=0,delay_count=0,n=0;
    wire login=$test$plusargs("login");
    wire autogen=$test$plusargs("vms552params");
    reg quiet=0;
    wire installing=$test$plusargs("kit=");
    wire restore=$test$plusargs("restore");
    reg library_seen=0, optional_seen=0;
    wire busy=cycle%7<3;
    wire [28:0] addr;
    wire [7:0] be,burst;
    wire [63:0] data;
    wire rd,wr,tx;
    reg [63:0] ram[0:2097151];
    reg [63:0] expected[0:127];
    reg [20:0] last_read;
    reg last_upper;
    reg [13:0] check_ram[0:2097151];
    // RAM uses one external beat per longword. Keep the existing
    // guest-oriented views for the disk and console assertions.
    wire [63:0] read_beat = last_read[20:10]==11'h7ff ? ram[last_read] :
        {25'b0,check_ram[last_read][last_upper*7+:7],ram[last_read][last_upper*32+:32]};
    emu #(.VIDEO_BIT_CLOCKS(174)) dut(.CLK_50M(clk),.RESET(reset),.OSD_STATUS(1'b0),.UART_RXD(rx),.UART_TXD(tx),
        .DDRAM_BUSY(busy),.DDRAM_ADDR(addr),.DDRAM_BE(be),.DDRAM_BURSTCNT(burst),
        .DDRAM_DIN(data),.DDRAM_DOUT(read_beat),.DDRAM_DOUT_READY(delay_count==1),
        .DDRAM_RD(rd),.DDRAM_WE(wr));
    localparam CRLF=16'h0d0a;
    localparam PROMPT={CRLF,"%%",CRLF,CRLF,"00000000  16",CRLF,">>>"};
    localparam TEXT={PROMPT,"D/P 200 5507D0",CRLF,">>>","S 200",CRLF,CRLF,"00000204  06",CRLF,">>>",
                     "E/G 5",CRLF,"      G      00000005      00000007",CRLF,">>>"};
    wire empty_test=$test$plusargs("empty");
    localparam EMPTY_TEXT={PROMPT,CRLF,">>>",CRLF,">>>","E/G 0",CRLF,
                           "      G      00000000      00000000",CRLF,">>>"};
    localparam EMPTY_LEN=$bits(EMPTY_TEXT)/8;
    wire ram_test=$test$plusargs("ram14");
    wire medium_memory=$test$plusargs("ram8");
    wire large_memory=ram_test || $test$plusargs("large");
    localparam RAM_TEXT={PROMPT,"D/P DFFFFC 12345678",CRLF,">>>",
        "E/P DFFFFC",CRLF,"      P      00DFFFFC      12345678",CRLF,">>>",
        "E/P F20008",CRLF,"      P      00F20008      03000295",CRLF,">>>"};
    localparam RAM_LEN=$bits(RAM_TEXT)/8;
    // MFPR #ACCS,R8 / HALT. Use the serial console in both builds.
    wire accs_test=$test$plusargs("accs");
    wire nofp=$test$plusargs("nofp");
    wire fp_installed=dut.FP_ARITH && !nofp;
    wire [7:0] accs_bit=fp_installed ? "1" : "0";
    localparam ACCS_PREFIX={PROMPT,"D/P 200 5828DB",CRLF,">>>","S 200",CRLF,CRLF,
        "00000204  06",CRLF,">>>","E/G 8",CRLF,"      G      00000008      0000000"};
    localparam ACCS_LEN=$bits(ACCS_PREFIX)/8+6;
    wire [8*ACCS_LEN-1:0] ACCS_TEXT={ACCS_PREFIX,accs_bit,CRLF,">>>"};
    // ADDD3 R2,R4,R6 / SUBD2 R4,R6 / MULF2 R4,R6 / DIVF2 R4,R6.
    // CVTDF R6,R8 / CVTFD R8,R8 / CVTRDL R8,R10 / CVTLD R10,R10 / HALT.
    // R2:R3 starts four D ulps above 1, R4:R5 is 2. The F instructions
    // must leave R7 intact. Check every accepted result, including R7.
    wire stress_test=$test$plusargs("stress");
    wire fp_test=$test$plusargs("fp");
    // At 219 ADDD3 #1,#2,(R0)+ followed by SUBD2 #1,-(R0)
    // and ADDF3 #1,0(R0),R8. Read the modified D value as an
    // F operand across the cache and compare every WBUS transfer.
    localparam FP_TEXT={PROMPT,"D/G 0 300",CRLF,">>>","D/G 2 4080",CRLF,">>>","D/G 3 40000",CRLF,">>>",
        "D/G 4 4100",CRLF,">>>","D/G 5 0",CRLF,">>>",
        "D/P 200 56545261",CRLF,">>>","D/P 204 44565462",CRLF,">>>",
        "D/P 208 54465654",CRLF,">>>","D/P 20C 58567656",CRLF,">>>",
        "D/P 210 6B585856",CRLF,">>>","D/P 214 5A6E5A58",CRLF,">>>","D/P 218 1008615A",CRLF,">>>",
        "D/P 21C 70086280",CRLF,">>>","D/P 220 A00841",CRLF,">>>","D/P 224 58",CRLF,">>>",
        "S 200",CRLF,CRLF,"00000226  06",CRLF,">>>",
        "E/G 6",CRLF,"      G      00000006      00004080",CRLF,">>>",
        "E/G 7",CRLF,"      G      00000007      00040000",CRLF,">>>",
        "E/G A",CRLF,"      G      0000000A      00004080",CRLF,">>>"};
    localparam FP_LEN=$bits(FP_TEXT)/8;
    localparam [607:0] FP_WORDS={32'h4140,32'h20000,32'h4080,32'h40000,32'h4100,32'h4080,
        32'h4080,32'b0,32'h4080,32'b0,32'b0,32'd1,32'h4080,32'b0,
        32'h4140,32'b0,32'h4100,32'b0,32'h4140};
    localparam FP_COUNT=$bits(FP_WORDS)/32;
    integer fp_reads=0;
    always @(posedge clk) begin
        if((fp_test || accs_test) && dut.machine.cpu.fp_read && dut.machine.cpu.commit) begin
            if(fp_reads>=FP_COUNT || dut.machine.cpu.wbus!==FP_WORDS[32*(FP_COUNT-1-fp_reads)+:32])
                $fatal(1,"FP750 WBUS word %d got %h",fp_reads,dut.machine.cpu.wbus);
            fp_reads<=fp_reads+1;
        end
    end
    localparam MBA={PROMPT,"D/P F28004 1",CRLF,">>>","D/P F28400 11",CRLF,">>>",
        "D/P F28800 80000002",CRLF,">>>","D/P F2800C 0",CRLF,">>>",
        "D/P F28010 FE00",CRLF,">>>","D/P F28400 39",CRLF,">>>",
        "E/P F28008",CRLF,"      P      00F28008      00002000",CRLF,">>>",
        "S 400",CRLF,CRLF,"00000404  06",CRLF,">>>",
        "E/G 5",CRLF,"      G      00000005      00000009",CRLF,">>>"};
    localparam M=$bits(MBA)/8;
    localparam BOOT={PROMPT,"B",CRLF,"%%",CRLF,"@"};
    localparam FLAGS={PROMPT,"B/800",CRLF,"%%",CRLF,"@"};
    localparam F=$bits(FLAGS)/8;
    // CONSOL.MIC scans 162–163 and 172–174. Exercise two errors
    // before a valid command, without resetting the CPU between them.
    integer slot=0, headers=0;
    wire named=$test$plusargs("named");
    wire direct=$test$plusargs("direct");
    wire eckal=$test$plusargs("eckal");
    wire explicit_name=named || (direct && !auto_boot);
    wire [47:0] direct_command=dut.hps_io.boot_dua1 ? "B DUA1" : dut.hps_io.dbboot ? "B DBA0" : "B DUA0";
    wire flags=$test$plusargs("flags") || named;
    localparam BAD_NAMES={PROMPT,"B ZZA0",CRLF,8'h0a,"?33",CRLF,">>>",
                          "B DDE0",CRLF,8'h0a,"?34",CRLF,">>>"};
    localparam NAMED_LEN=$bits(BAD_NAMES)/8+10+8;
    reg [79:0] boot_line;
    localparam DIRECT_LEN=$bits(PROMPT)/8+6+8;
    wire [8*NAMED_LEN-1:0] named_text={BAD_NAMES,boot_line,CRLF,"%%",CRLF,8'h0a,"@"};
    wire [8*DIRECT_LEN-1:0] direct_text={PROMPT,direct_command,CRLF,"%%",CRLF,8'h0a,"@"};
    initial begin
        if(!$value$plusargs("named=%d",slot)) slot=0;
        if($test$plusargs("direct")) slot=$test$plusargs("dbboot") ? 1 : 2;
        case(slot)
            0: boot_line="B/800 DDA0";
            1: boot_line="B/800 DBB1";
            2: boot_line="B/800 DUCA";
            3: boot_line="B/800 CSDF";
            default: $fatal(1,"Invalid boot ROM slot");
        endcase
    end
    // MTPR #0F02,#23 from RAM must reach DD with no external reset.
    localparam REBOOT={"D/P 200 F028FDA",CRLF,">>>","D/P 204 230000",CRLF,">>>",
                       "S 200",CRLF,CRLF,"%%",CRLF,"@"};
    localparam R=$bits(REBOOT)/8;
    wire reboot=$test$plusargs("reboot");
    wire [31:0] boot_length=named ? NAMED_LEN : explicit_name ? DIRECT_LEN : reboot ? R : auto_boot ? A : flags ? F : B;
    localparam AUTO_BOOT={CRLF,"%%",CRLF,CRLF,"%%",CRLF,"@"};
    localparam A=$bits(AUTO_BOOT)/8;
    wire auto_boot=$test$plusargs("auto");
    localparam B=$bits(BOOT)/8;
    localparam N=$bits(TEXT)/8;
    reg [343:0] phase_message=0;
    reg [159:0] recent=0;
    reg banner=0;
    wire progress=$test$plusargs("progress");
    wire tap_test=$test$plusargs("taptest");
    wire vector_test=$test$plusargs("xevector");
    wire net_test=$test$plusargs("nettest") || vector_test;
    wire trace_deuna=$test$plusargs("trace_deuna");
    always @(posedge clk) if(trace_deuna && dut.machine.deuna_ready)
        $display("DEUNA %s %h lanes %h data %h",dut.machine.memory_write ? "W" : "R",
            dut.machine.memory_address,dut.machine.memory_lanes,
            dut.machine.memory_write ? dut.machine.memory_write_data : dut.machine.deuna_data);
`ifdef KA750_DEUNA
    always @(posedge clk) if(trace_deuna && net_test && dut.machine.network &&
                            (dut.machine.bus_done || dut.machine.bus_fault))
        $display("NET bus %h physical %h data %h fault %b state %h mode %h",
            dut.machine.deuna_address,dut.machine.dma_address,dut.machine.dma_read,dut.machine.bus_fault,
            dut.machine.ethernet.port.pcsr0,dut.machine.ethernet.port.mode);
`endif
    integer persistent_fault=0;
    // Ordinary fixtures supply already initialised memory (including
    // a warm restart block). +cold exercises the physical DDR sweep.
    integer cleared=0;
    initial begin
        @(negedge clk);
        if(!$test$plusargs("cold")) dut.init_word=22'h380000;
        else begin
            ram[0]='1; check_ram[0]='1;
            ram['h1bffff]='1; check_ram['h1bffff]='1;
            wait(!dut.initializing);
            @(negedge clk);
            if(cleared!='h380000 || |ram[0] || |check_ram[0] ||
               |ram['h1bffff] || |check_ram['h1bffff]) $fatal(1,"cold RAM");
            $display("PASS cold initialization of 14 MiB with ECC");
        end
    end
    reg stalled=0;
    reg [100:0] previous;
    always @(posedge clk) begin
        cycle<=cycle+1;
        if(installing && dut.terminal.valid) begin
            // The installer retries BACKUP errors. A retry is a test failure.
            if(recent=="ing library saveset.") begin
                if(library_seen) $fatal(1,"library restore retried");
                library_seen<=1;
            end
            if(recent=="ng optional saveset.") begin
                if(!library_seen || optional_seen) $fatal(1,"optional restore out of sequence");
                optional_seen<=1;
                $fflush();
            end
        end
        if(progress && cycle%10000000==0) begin
            $display("cycle %d PC %h uPC %h IR %h reads %d last LBN %h writes %d",cycle,
                dut.pc,dut.machine.address,dut.ir,dut.hps_io.reads,dut.disk_lba,dut.hps_io.writes);
            $fflush();
        end
        if((dut.hps_io.reads>0 || dut.hps_io.kit_reads>0) && (dut.unsupported || dut.parity_error || !dut.present)) begin
            persistent_fault<=persistent_fault+1;
            if(persistent_fault==1024)
                $fatal(1,"CPU fault PC %h uPC %h IR %h unsupported %b parity %b present %b",
                       dut.pc,dut.machine.address,dut.ir,dut.unsupported,dut.parity_error,dut.present);
        end else persistent_fault<=0;
        if(cycle>($test$plusargs("cold") ? 10000000 : 0) + ($test$plusargs("full_di") ? 64'd60000000000 : $test$plusargs("dpm_survey") ? 64'd12000000000 : ($test$plusargs("eckaa") || $test$plusargs("eckal")) ? 64'd1000000000 : $test$plusargs("rdm") ? 40000000 : autogen ? 64'd11000000000 : installing ? 64'd6500000000 : login ? 64'd3000000000 : dut.hps_io.loaded ? 800000000 : $test$plusargs("slow") ? 20000000 : 10000000)) $fatal(1,"timeout at %h, serial count %d",dut.machine.address,n);
        if(delay_count!=0) delay_count<=delay_count-1;
        if(stalled && {addr,be,data}!==previous) $fatal(1,"unstable DDR write");
        stalled<=wr && busy;
        previous<={addr,be,data};
        if((wr || rd) && !busy) begin
            if(dut.initializing && addr[28:10]!=19'h187ff) begin
                if(!wr || rd || data!==0 || be!==8'hff || burst!=1 ||
                   addr!=={7'h18,cleared[0],cleared[21:1]})
                    $fatal(1,"cold write %h at %d",addr,cleared);
                cleared<=cleared+1;
            end
            if(rd===wr || burst!==1 || addr[28:22]!==7'h18 ||
               (!dut.initializing && {1'b0,addr[20:0],3'b0}>=dut.machine.installed_bytes &&
                !(dut.DEUNA && addr[28:10]==19'h187ff && !((dut.cpu_rd || dut.cpu_wr) && !dut.cpu_busy))) || delay_count!=0)
                $fatal(1,"DDR address/command %h",addr);
            if(rd) begin last_read<=addr[20:0];last_upper<=addr[21];delay_count<=5;end
            else if(addr[28:10]==19'h187ff) begin
                for(integer i=0;i<8;i=i+1) if(be[i]) ram[addr[20:0]][8*i+:8]<=data[8*i+:8];
            end else begin
                if(be!==8'hff) $fatal(1,"partial ECC beat");
                ram[addr[20:0]][addr[21]*32+:32]<=data[31:0];
                check_ram[addr[20:0]][addr[21]*7+:7]<=data[38:32];
            end
        end
        if(dut.machine.boot_selected && dut.machine.memory_request && dut.machine.memory_ready) begin
            if(dut.machine.memory_write) $fatal(1,"write to boot ROM");
            if((explicit_name || eckal) && dut.machine.prefetch) begin
                // One header and one speculative longword per slot.
                if(dut.machine.memory_address!=='hf20400+256*((direct || eckal || headers<8) ? headers/2 :
                   headers<10 ? 0 : (headers-10)/2)+4*(headers%2))
                    $fatal(1,"unexpected header %d address %h",headers,dut.machine.memory_address);
                headers<=headers+1;
            end else begin
                if(dut.machine.memory_address!=='hf20400+4*beats)
                    $fatal(1,"unexpected boot ROM access %h",dut.machine.memory_address);
                beats<=beats+1;
            end
        end
        if(dut.terminal.valid) begin
            if(autogen) phase_message<={phase_message[335:0],dut.terminal.raw};
            recent<={recent[151:0],dut.terminal.raw};
            if(recent[119:0]=="VAX/VMS Version") banner<=1;
            if($test$plusargs("rdm") || $test$plusargs("notape")) $write("%c",dut.terminal.raw);
            else if(stress_test) begin
                if(n<$bits(PROMPT)/8 && dut.terminal.raw!==PROMPT[8*($bits(PROMPT)/8-1-n)+:8])
                    $fatal(1,"stress startup byte %d",n);
            end else if(net_test) begin
                if(trace_deuna) $write("%c",dut.terminal.raw);
            end else if(empty_test) begin
                if(n>=EMPTY_LEN || dut.terminal.raw!==EMPTY_TEXT[8*(EMPTY_LEN-1-n)+:8])
                    $fatal(1,"empty line byte %d got %h expected %h",n,dut.terminal.raw,EMPTY_TEXT[8*(EMPTY_LEN-1-n)+:8]);
            end else if(ram_test) begin
                if(n>=RAM_LEN || dut.terminal.raw!==RAM_TEXT[8*(RAM_LEN-1-n)+:8])
                    $fatal(1,"RAM serial byte %d got %h expected %h",n,dut.terminal.raw,RAM_TEXT[8*(RAM_LEN-1-n)+:8]);
            end else if(accs_test) begin
                if(n>=ACCS_LEN || dut.terminal.raw!==ACCS_TEXT[8*(ACCS_LEN-1-n)+:8])
                    $fatal(1,"ACCS serial byte %d got %h expected %h",n,dut.terminal.raw,ACCS_TEXT[8*(ACCS_LEN-1-n)+:8]);
            end else if(fp_test) begin
                if(n>=FP_LEN || dut.terminal.raw!==FP_TEXT[8*(FP_LEN-1-n)+:8])
                    $fatal(1,"FP serial byte %d got %h expected %h",n,dut.terminal.raw,FP_TEXT[8*(FP_LEN-1-n)+:8]);
            end else if(dut.hps_io.mba_test) begin
                if(n>=M || dut.terminal.raw!==MBA[8*(M-1-n)+:8])
                    $fatal(1,"MBA byte %d got %h expected %h",n,dut.terminal.raw,MBA[8*(M-1-n)+:8]);
            end else if(n>=N+boot_length && dut.hps_io.loaded) begin
                if(!quiet) $write("%c",dut.terminal.raw);
            end
            else if(n>=N) begin
                if(named ? (n>=N+NAMED_LEN ||
                            dut.terminal.raw!==named_text[8*(N+NAMED_LEN-1-n)+:8]) :
                   explicit_name ? (n>=N+DIRECT_LEN || dut.terminal.raw!==direct_text[8*(N+DIRECT_LEN-1-n)+:8]) :
                   reboot ? (n>=N+R || dut.terminal.raw!==REBOOT[8*(N+R-1-n)+:8]) :
                   auto_boot ? (n>=N+A || dut.terminal.raw!==AUTO_BOOT[8*(N+A-1-n)+:8]) :
                   flags ? (n>=N+F || dut.terminal.raw!==FLAGS[8*(N+F-1-n)+:8]) :
                           (n>=N+B || dut.terminal.raw!==BOOT[8*(N+B-1-n)+:8]))
                    $fatal(1,"DD serial byte %d got %h",n,dut.terminal.raw);
            end else if(dut.terminal.raw!==TEXT[8*(N-1-n)+:8])
                $fatal(1,"serial byte %d got %h",n,dut.terminal.raw);
            n<=n+1;
        end
    end
    task automatic local_key(input [8:0] code);
        begin
            dut.hps_io.key_event={~dut.hps_io.key_event[10],1'b1,code};
            repeat(3) @(negedge clk);
            dut.hps_io.key_event={~dut.hps_io.key_event[10],1'b0,code};
            repeat(3) @(negedge clk);
        end
    endtask
    task automatic command(input string line, input integer extra);
        integer start;
        reg [7:0] ch;
        begin
            start=n;
            for(integer i=0;i<=line.len();i=i+1) begin
                ch=i==line.len() ? 8'd13 : line[i];
                rx=0; repeat(174) @(negedge clk);
                for(integer j=0;j<8;j=j+1) begin
                    rx=ch[j];repeat(174) @(negedge clk);
                end
                rx=1;repeat(174) @(negedge clk);
                while(n<start+i+1) @(negedge clk);
            end
            while(n<start+line.len()+extra) @(negedge clk);
        end
    endtask
    task automatic boot58_line(input string line);
        repeat(20000) @(negedge clk);
        command(line,1);
        wait(recent[55:0]=="BOOT58>");
    endtask

`ifdef KA750_RDM
    // Keep one live monitor session. A failure in a group must not hide
    // failures in other groups, or be counted as a completed range.
    integer failed_groups=0,skipped_groups=0;
    task automatic dpm_range(input byte unsigned first,last);
        integer expected_number;
        bit failed,skipped,end_pass;
        string marker,line;
        begin
            expected_number=first;failed=0;skipped=0;end_pass=0;
            marker=$sformatf("%02x,",first);marker=marker.toupper();
            line=full_di ? "DI" : $sformatf("DI TE:%02x %02x",first,last);
            command(line.toupper(),1);
            while(recent[31:0]!="MIC>") begin
                @(negedge clk);
                if(dut.terminal.valid) begin
                    if({recent[15:0],dut.terminal.raw}=={marker[0],marker[1],marker[2]}) begin
                        // A complete DI can take over an hour in RTL.
                        // Expose the last monitor marker in redirected CI logs.
                        if(full_di) $fflush();
                        if(first==1 && expected_number==8'h15) check_wh_order=0;
                        expected_number++;
                        marker=$sformatf("%02x,",expected_number);marker=marker.toupper();
                    end
                    if(recent[47:0]=="?ERROR" || recent[31:0]=="HUNG" ||
                       recent[31:0]=="STOP" || recent[63:0]=="?INVALID") failed=1;
                    if(recent[111:0]=="END OF PASS 01") end_pass=1;
                    if(recent[55:0]=="SKIPPED") skipped=1;
                end
            end
            if(failed || expected_number!=last+1 || (full_di && !end_pass)) begin
                failed_groups++;
                $display(" DI %02X-%02X FAILED or incomplete, last marker %02X",first,last,expected_number-1);
            end else if(skipped) begin
                skipped_groups++;
                $display(" DI %02X-%02X contains skips",first,last);
            end else $display(" DI %02X-%02X complete",first,last);
            $fflush();
            repeat(50000) @(negedge clk);
        end
    endtask
`endif
    // Exercise the same DEPOSIT / START / EXAMINE path as the board.
    // No direct RAM initialization. Each iteration stores one value
    // through R2 and immediately reads it back for the running XOR.
    bit stress_running=0;
    integer stress_stores=0, stress_reads=0;
    reg [31:0] value=32'h12345678;
    wire [31:0] sum=value*3+(4096-stress_stores);
    wire [31:0] rotated={sum[26:0],sum[31:27]};
    always @(posedge clk) if(stress_running) begin
        if(dut.machine.cpu.fp_read && dut.machine.cpu.commit) stress_reads<=stress_reads+1;
        if(dut.machine.memory_request && dut.machine.memory_write && dut.machine.memory_ready &&
           dut.machine.memory_address==32'h300) begin
            if(dut.machine.memory_lanes!==15 || dut.machine.memory_write_data!==rotated)
                $fatal(1,"iteration %d DDR value %h expected %h",stress_stores,dut.machine.memory_write_data,rotated);
            stress_stores<=stress_stores+1;
            value<=rotated;
        end
    end
    // Change the live OSD bits on the falling edge, with a VAX program
    // still running. Count board clocks between equal amounts of work.
    longint speed_start, last_tick=0, last_span=0, enables=0, start_enables;
    always @(posedge clk) if(stress_running) begin
        if(dut.machine.cpu_advance) enables<=enables+1;
        if(dut.machine.cpu.usec) begin
            if(last_tick && cycle-last_tick!=20)
                $fatal(1,"timer period %d",cycle-last_tick);
            last_tick<=cycle;
        end
        if(dut.reset || dut.cpu_reset) $fatal(1,"speed change reset the core");
    end
    integer speed_segment=0;
    always @(negedge clk) if(stress_running && stress_stores==256+speed_segment*768) begin
        if(speed_segment!=0) begin
            longint span, error;
            integer expected;
            span=cycle-speed_start;
            case(speed_segment)
                1: expected=33;
                2: expected=65;
                3: expected=108;
                4: expected=160;
                default: expected=256;
            endcase
            error=256*(enables-start_enables)-span*expected;
            if(error < -1024 || error > 1024 || (last_span && span>=last_span))
                $fatal(1,"speed %d clocks %d error %d",speed_segment,span,error);
            if(speed_segment==5) $display("Max used %0d clocks",span);
            else $display("Speed %0dx used %0d clocks",speed_segment,span);
            last_span=span;
        end
        start_enables=enables;
        speed_start=cycle;
        speed_segment=speed_segment+1;
        dut.hps_io.requested[15:13]=speed_segment<5 ? speed_segment : 0;
    end
    task automatic stress_program;
        begin
            command("D/G 0 1000",5);
            command("D/G 1 12345678",5);
            command("D/G 2 300",5);
            command("D/G 3 0",5);
            command("D/G 4 0",5);
            command("D/G 5 0",5);
            // MULL2 #3,R1 / ADDL2 R0,R1 / ROTL #5,R1,R1
            // MOVL R1,(R2) / XORL2 (R2),R3 / ADDD2 #1,R4
            // SOBGTR R0,200 / HALT
            command("D/P 200 C05103C4",5);
            command("D/P 204 59C5150",5);
            command("D/P 208 51D05151",5);
            command("D/P 20C 5362CC62",5);
            command("D/P 210 F5540860",5);
            command("D/P 214 EA50",5);
            stress_running=1;
            command("S 200",21);
            if(speed_segment!=6 || !last_tick || recent[135:0]!=={"00000217  06",CRLF,">>>"} || stress_stores!=4096 ||
               stress_reads!=(fp_installed ? 8192 : 0) || ram[96][31:0]!==32'ha79a0001)
                $fatal(1,"stress stop %h writes %d reads %d memory %h",recent,stress_stores,stress_reads,ram[96]);
            command("E/G 3",42);
            if(recent[103:0]!=={"196DCCA4",CRLF,">>>"}) $fatal(1,"XOR checksum %h",recent);
            command("E/G 4",42);
            if(recent[103:0]!=={"00004680",CRLF,">>>"}) $fatal(1,"D accumulator %h",recent);
            command("E/G 5",42);
            if(recent[103:0]!=={"00000000",CRLF,">>>"}) $fatal(1,"D tail %h",recent);
            $display("PASS 4096 integer, D-floating and DDR iterations with FP750=%b",fp_installed);
        end
    endtask
`ifdef KA750_DEUNA
    // Program the DEUNA with MOVW R0,(R1) / HALT, through the same
    // serial commands available on the MiSTer. No direct guest RAM writes.
    task automatic port_word(input string value, input string op);
        begin
            command({"D/G 0 ",value},5);
            command(op,21);
            if(recent[71:0]!={"  06",CRLF,">>>"})
                $fatal(1,"DEUNA MOVW failed %h",recent);
        end
    endtask
    integer xe_grants=0;
    always @(posedge clk) if(vector_test && dut.machine.br5_grant) begin
        if(!dut.machine.deuna_vector || dut.machine.br5_request!==10'h250 || xe_grants>=2)
            $fatal(1,"unexpected XE grant %d at PC %h",xe_grants,dut.pc);
        xe_grants<=xe_grants+1;
    end
    task automatic vector_program;
        begin
            // SCBB=0, ISP=1800. Enable interrupts with reset DNI set,
            // lower IPL, INCL R4, clear DNI and request GETPCBB, INCL
            // R4 again, clear DNI and disable interrupts, then HALT.
            // Vector 120 octal + UBI bias leads to INCL R3 / REI on ISP.
            // The handler deliberately leaves PCSR0 untouched.
            command("D/G E 1800",5);
            command("D/G 0 40",5);
            command("D/G 1 FFF948",5);
            command("D/G 2 841",5);
            command("D/G 3 0",5);
            command("D/G 4 0",5);
            command("D/G 5 800",5);
            command("D/G 6 1800",5);
            command("D/P 250 301",5);
            command("D/P 300 253D6",5);
            command("D/P 200 DA1100DA",5);
            command("D/P 204 50B00456",5);
            command("D/P 208 1207DA61",5);
            command("D/P 20C 52B054D6",5);
            command("D/P 210 B054D661",5);
            command("D/P 214 00006155",5);
            command("S 200",21);
            if(xe_grants!=2 || recent[135:0]!=={"00000217  06",CRLF,">>>"})
                $fatal(1,"DEUNA interrupt return %d %h",xe_grants,recent);
            command("E/G 3",42);
            if(recent[103:0]!=={"00000002",CRLF,">>>"}) $fatal(1,"XE handler count");
            command("E/G 4",42);
            if(recent[103:0]!=={"00000002",CRLF,">>>"}) $fatal(1,"REI progress");
            $display("PASS DEUNA BR5 twice with uncleared DNI across REI, foreground resumed");
        end
    endtask
    task automatic network_test;
        integer tap_fd, scanned;
        reg [63:0] reply_word;
        begin
            // Page 0 maps to guest 1000. PCB at 0, format at 40,
            // TX/RX rings at 80/A0, payload at 100 and receive area at 180.
            command("D/P F30800 80000008",5);
            command("D/P 1000 00400009",5);
            command("D/P 1004 0",5);
            command("D/P 1040 05000080",5);
            command("D/P 1044 00A00001",5);
            command("D/P 1048 00020600",5);
            if(tap_test) command("D/P 1080 0100002A",5);
            else command("D/P 1080 0100000E",5);
            command("D/P 1084 8300",5);
            command("D/P 10A0 01800080",5);
            command("D/P 10A4 8000",5);
            command("D/P 1100 FFFFFFFF",5);
            command("D/P 1104 FFFF",5);
            command("D/P 1108 0",5);
            if(tap_test) begin
                // ARP who-has 192.0.2.1, tell 192.0.2.2.
                command("D/P 110C 01000608",5);
                command("D/P 1110 04060008",5);
                command("D/P 1114 56020100",5);
                command("D/P 1118 01500700",5);
                command("D/P 111C 020200C0",5);
                command("D/P 1120 0",5);
                command("D/P 1124 00C00000",5);
                command("D/P 1128 00000102",5);
            end else command("D/P 110C B588",5);
            command("D/P 200 6150B0",5);
            command("D/P 204 6150B0",5);
            command("D/P 208 6150B0",5);
            command("D/P 20C 6150B0",5);
            command("D/P 210 6150B0",5);
            command("D/P 214 6150B0",5);
            command("D/P 218 6150B0",5);
            command("D/P 21C 6150B0",5);
            command("D/P 220 6150B0",5);
            command("D/G 1 FFF948",5);
            // Only the first MOVW uses START, which asserts bus INIT.
            // Continue from each HALT to preserve the controller setup.
            // Reset PCBB is zero. Interrupts stay disabled during HALT.
            port_word("801","S 200");
            port_word("802","C");

            // XEDRIVER setup. Write the physical address and mode,
            // then read and replace 32 System ID words before START.
            command("D/P 1000 56020005",5);
            command("D/P 1004 01500700",5);
            port_word("802","C");
            command("D/P 1000 1001000D",5);
            port_word("802","C");
            command("D/P 1000 00C00012",5);
            command("D/P 1004 00200000",5);
            port_word("802","C");
            if(ram['h21d][63:32]!==32'h07005602 || ram['h21e][15:0]!==16'h0150 ||
               ram['h21a][63:48]!==16'h0260) $fatal(1,"mapped System ID read");
            command("D/P 10E4 41020002",5);
            command("D/P 1000 00C00013",5);
            port_word("802","C");
            command("D/P 10E4 0",5);
            command("D/P 1000 00C00012",5);
            port_word("802","C");
            if(ram['h21c][63:32]!==32'h41020002 || dut.machine.ethernet.port.pcsr0!==16'h0882)
                $fatal(1,"mapped System ID replacement");
            $display("PASS DEUNA address, mode and 32-word System ID through UNIBUS");
            port_word("804","C");
            if(ram['h1ffc03]!==64'h4b413735304e0101) $fatal(1,"missing signature");
            ram['h1ffc02]=1;
            wait(dut.link_up);
            port_word("808","C");
            if(ram['h1ffc00]!==64 || ram['h1ffc08]!==64'h5602ffffffffffff ||
               ram['h1ffc09]!==(tap_test ? 64'h0100060801500700 : 64'h0000b58801500700) ||
               ram['h1ffc0f][63:32] !==(tap_test ? 32'h937d619b : 32'h3b007466) || ram['h210][63:32]!=='h2300)
                $fatal(1,"mailbox transmit %h %h %h %h %h",ram['h1ffc00],
                    ram['h1ffc08],ram['h1ffc09],ram['h1ffc0f],ram['h210]);
            ram['h1ffc00]=0;
            if(tap_test) begin
                // Exchange one frame with tests/deuna_tap.py. Pause simulated
                // time while Linux runs so host scheduling cannot expire link.
                $write("KA750_TX");
                for(integer j=0;j<8;j++) $write(" %016x",ram['h1ffc08+j]);
                $display("");
                $fflush();
                tap_fd=$fopen("/dev/stdin","r");
                if(!tap_fd) $fatal(1,"TAP input");
                for(integer j=0;j<8;j++) begin
                    scanned=$fscanf(tap_fd,"%h",reply_word);
                    if(scanned!=1) $fatal(1,"missing ARP response");
                    ram['h1ffe00+j]=reply_word;
                end
                $fclose(tap_fd);
                ram['h1ffc01]=64;
                wait(ram['h214][63:32]==32'h00400300);
                if(ram['h1ffc01]!==0) $fatal(1,"unconsumed reply");
            end else begin
                // Model a distinct unicast reply. Include a 47-byte
                // payload to exercise the last partial word on both buses.
                ram['h1ffe00]=64'h0002015007005602;
                ram['h1ffe01]=64'h0100b58801000000;
                ram['h1ffe02]=64'h0908070605040302;
                ram['h1ffe03]=64'h11100f0e0d0c0b0a;
                ram['h1ffe04]=64'h1918171615141312;
                ram['h1ffe05]=64'h21201f1e1d1c1b1a;
                ram['h1ffe06]=64'h2928272625242322;
                ram['h1ffe07]=64'h4688b72e2d2c2b2a;
                ram['h1ffe08]=64'h000000000000006d;
                ram['h1ffc01]=65;
                wait(ram['h214][63:32]==32'h00410300);
                if(ram['h1ffc01]!==0 || ram['h238][7:0]!==ram['h1ffe08][7:0])
                    $fatal(1,"receive descriptor %h",ram['h214]);
            end
            for(integer j=0;j<8;j++) if(ram['h230+j]!==ram['h1ffe00+j])
                $fatal(1,"receive DMA word %d",j);
            command("E/P 1180",42);
            if(recent[103:0]!={"07005602",CRLF,">>>"}) $fatal(1,"RX console examine %h",recent);
            $display("PASS serial MOVW, DEUNA, UI750 mapped DMA, DDR mailbox, RX and TX");
        end
    endtask
`endif
    // The VMS installer disables echo for account setup. Use unique
    // disposable values only inside the nonpersistent disk overlay.
    task automatic hidden_line(input string line);
        reg [7:0] ch;
        begin
            repeat(30000) @(negedge clk);
            for(integer i=0;i<=line.len();i++) begin
                ch=i==line.len() ? 8'd13 : line[i];
                rx=0; repeat(174) @(negedge clk);
                for(integer j=0;j<8;j++) begin
                    rx=ch[j]; repeat(174) @(negedge clk);
                end
                rx=1; repeat(8000) @(negedge clk);
            end
        end
    endtask
    task automatic run_autogen;
        integer random_fd, bytes_read, baseline;
        reg [79:0] token;
        begin
            repeat(30000) @(negedge clk);
            command("NO",1);
            random_fd=$fopen("/dev/urandom","rb");
            if(!random_fd) $fatal(1,"missing random source");
            quiet=1;
            for(integer account=0;account<3;account++) begin
                case(account)
                    0: wait(recent[87:0]=="for SYSTEM:");
                    1: wait(recent[95:0]=="for SYSTEST:");
                    2: wait(recent[79:0]=="for FIELD:");
                endcase
                bytes_read=$fread(token,random_fd);
                if(bytes_read!=10) $fatal(1,"short random read");
                hidden_line($sformatf("%020X",token));
                wait(recent[135:0]=="for verification:");
                hidden_line($sformatf("%020X",token));
                token=0;
            end
            $fclose(random_fd);
            $display("PASS VMS standalone account prompts");
            wait(recent[95:0]=="Keys? (Y/N):" || recent[87:0]=="kit? (Y/N):");
            if(recent[87:0]=="kit? (Y/N):") begin
                // The V5.5-2 installation procedure can branch from
                // RETRY_MUP0 to RETRY_MUP to confirm skipping the kit.
                $display("VMS Mandatory Update kit prompt");
                repeat(30000) @(negedge clk);
                command("NO",1);
                wait(recent[95:0]=="Keys? (Y/N):" || recent[111:0]=="Update? (Y/N):");
                if(recent[111:0]=="Update? (Y/N):") begin
                    $display("VMS Mandatory Update cancellation prompt");
                    repeat(30000) @(negedge clk);
                    command("YES",1);
                    wait(recent[95:0]=="Keys? (Y/N):");
                end
            end
            quiet=0;
            repeat(30000) @(negedge clk);
            command("NO",1);
            wait(recent[127:0]=="Running AUTOGEN ");
            wait(recent[119:0]=="SETPARAMS phase");
            baseline=dut.hps_io.writes;
            wait(phase_message=="SETPARAMS phase has successfully completed.");
            if(dut.hps_io.writes<=baseline) $fatal(1,"SETPARAMS did not write system disk");
            $display("PASS AUTOGEN SETPARAMS on the restored V5.5-2 disk");
        end
    endtask
    // VMS2055 on read-only CD. Never write either host file.
    task automatic install_cd;
        integer before_kit, before_verify, before_writes;
        begin
            wait(recent[63:0]=="HH:MM)  ");
            repeat(30000) @(negedge clk);
            command("26-DEC-2026 15:00",1);
            if(dut.hps_io.bootcd) begin
                wait(recent[79:0]=="available:");
                repeat(30000) @(negedge clk);
                command("YES",1);
                wait(recent[15:0]=="$ ");
                repeat(30000) @(negedge clk);
                before_kit=dut.hps_io.kit_reads;
                command("BACKUP/IMAGE/VERIFY DUA1:VMS2055.B/SAVE_SET DUA0:",1);
                wait(recent[159:0]=="BACKUP-I-STARTVERIFY");
                before_verify=dut.hps_io.readbacks;
                wait(recent[143:0]=="%BACKUP-I-PROCDONE");
                if(!dut.hps_io.writes || dut.hps_io.readbacks<=before_verify || dut.hps_io.kit_reads<=before_kit)
                    $fatal(1,"missing CD restore transfers");
                $display("PASS standalone BACKUP from CD with RD54 overlay");
            end else begin
                wait(recent[55:0]=="HH:MM) ");
                repeat(30000) @(negedge clk);
                command("26-DEC-2026 15:01",1);
                wait(recent[103:0]=="VAXVMSV2055]:");
                repeat(30000) @(negedge clk);
                command("",1);
                wait(recent[55:0]==" media:");
                repeat(30000) @(negedge clk);
                before_kit=dut.hps_io.kit_reads;
                command("DUA1:",1);
                wait(recent[159:0]=="y to be mounted? [N]");
                repeat(30000) @(negedge clk);
                command("YES",1);
                wait(recent[159:0]=="library files? (Y/N)");
                if(dut.hps_io.kit_reads<=before_kit) $fatal(1,"no CD access after mount");
                $display("PASS BI55-2 installer mounted DUA1 distribution CD");
                if(autogen || $test$plusargs("vms552files")) begin
                    repeat(30000) @(negedge clk);
                    if($test$plusargs("vms552files")) command("YES",1);
                    else command("NO",1);
                    wait(recent[159:0]=="ptional files? (Y/N)");
                    repeat(30000) @(negedge clk);
                    if($test$plusargs("vms552files")) command("YES",1);
                    else command("NO",1);
                    wait(recent[159:0]=="ndows support? (Y/N)");
                    repeat(30000) @(negedge clk);
                    command("NO",1);
                    wait(recent[159:0]==" this correct? (Y/N)");
                    repeat(30000) @(negedge clk);
                    before_writes=dut.hps_io.writes;
                    before_kit=dut.hps_io.kit_reads;
                    command("YES",1);
                    if($test$plusargs("vms552files")) begin
                        wait(recent[159:0]=="library save set ...");
                        wait(recent[159:0]=="ptional save set ...");
                    end
                    wait(recent[159:0]=="luster member? (Y/N)");
                    if($test$plusargs("vms552files")) begin
                        if(dut.hps_io.kit_reads<=before_kit || dut.hps_io.writes<=before_writes)
                            $fatal(1,"missing VMS saveset transfers");
                        $display("PASS VMS library and optional files through cluster question");
                    end
                    if(autogen) run_autogen();
                end
            end
        end
    endtask
    // VMS046 REQUIRED and the RD54 kit. Stop before account setup.
    // The kit remains write protected and DUA0 writes use the overlay.
    task automatic install_kit;
        integer initial_reads,initial_writes;
        begin
            wait(recent[63:0]=="HH:MM)  ");
            $fflush();
            repeat(30000) @(negedge clk);
            command("25-DEC-1989 12:00",1);
            wait(recent[71:0]==" HH:MM): ");
            $fflush();
            repeat(30000) @(negedge clk);
            command("25-DEC-1989 12:01",1);
            wait(recent[95:0]=="kit (DDCU): ");
            $fflush();
            repeat(30000) @(negedge clk);
            initial_reads=dut.hps_io.kit_reads;
            command("DUA1:",1);
            wait(recent[143:0]=="system disks [N]? ");
            $fflush();
            repeat(30000) @(negedge clk);
            command("N",1);
            wait(recent[135:0]=="system disk [N]? ");
            $fflush();
            repeat(30000) @(negedge clk);
            command("N",1);
            wait(dut.hps_io.kit_reads>initial_reads);
            initial_writes=dut.hps_io.writes;
            wait(library_seen && dut.hps_io.kit_reads>=initial_reads+128 && dut.hps_io.writes>=initial_writes+64);
            $display("PASS installer DUA1 reads %d and DUA0 writes %d after kit selection",
                dut.hps_io.kit_reads-initial_reads,dut.hps_io.writes-initial_writes);
            $fflush();
            if(restore) begin
                wait(recent[151:0]=="following accounts:");
                if(!optional_seen || dut.hps_io.readbacks==0) $fatal(1,"missing optional restore or readback");
                $display("PASS library and optional savesets reached account setup, kit reads %d system writes %d readbacks %d",
                    dut.hps_io.kit_reads,dut.hps_io.writes,dut.hps_io.readbacks);
            end
        end
    endtask
    initial begin
        @(negedge clk);
        if((autogen || $test$plusargs("vms552files")) && (!dut.hps_io.cdkit || dut.hps_io.bootcd))
            $fatal(1,"vms552params/vms552files requires a restored +cdkit DUA0 boot");
        if(dut.hps_io.bootcd && !dut.hps_io.cdkit) $fatal(1,"bootcd needs cdkit");
        if(dut.hps_io.cdkit && (!installing || !direct || restore || dut.hps_io.iso))
            $fatal(1,"cdkit needs +direct +kit and excludes +iso and +restore");
        if(restore && !installing) $fatal(1,"restore needs +kit");
        if(installing && (login || accs_test || fp_test || dut.hps_io.mba_test ||
                          $test$plusargs("warm") || $test$plusargs("rh") || $test$plusargs("rb") ||
                          dut.hps_io.dbboot || !dut.hps_io.kit || !dut.hps_io.disk ||
                          !$test$plusargs("dd") || !dut.hps_io.loaded || flags))
            $fatal(1,"kit requires a standalone +dd +tape +disk DU boot");
        if(direct && (flags || reboot || ($test$plusargs("dd") && (!dut.hps_io.loaded || !dut.hps_io.disk))))
            $fatal(1,"direct boot needs unflagged B or auto and both images for +dd");
        if(login && (!$test$plusargs("dd") || !dut.hps_io.loaded || !dut.hps_io.disk || (flags && !dut.hps_io.dbboot)))
            $fatal(1,"login requires +dd +tape and +disk with +flags only for DB");
        $readmemh("dd.hex",expected);
        repeat(8) @(negedge clk);
        // In both secure positions INIT has no effect. OFF holds the
        // processor in reset even when the button is released.
        for(integer k=0;k<5;k=k+1) begin
            dut.hps_io.requested={118'b0,k[2:0],7'd1};
            repeat(2) @(negedge clk);
            if(dut.secure!==(k==1 || k==4) || dut.source[9]!==!(k==1 || k==4))
                $fatal(1,"key %d INIT status=%h secure=%b reset=%b",k,dut.status[9:0],dut.secure,dut.source[9]);
            dut.hps_io.requested[0]=0;
            repeat(2) @(negedge clk);
            if(dut.source[9]!==(k==2)) $fatal(1,"key %d OFF",k);
        end
        dut.hps_io.requested[9:7]=0;
        if($test$plusargs("warm") || $test$plusargs("rh") || $test$plusargs("rb")) begin
            dut.hps_io.requested[5:4]=$test$plusargs("rb") ? 3 : 2;
            // Self pointer zero, restart PC 400, zero checksum and warm flag.
            if($test$plusargs("warm")) begin
                ram[0]=64'h0000040000000000;
                check_ram[0][13:7]=7'h2a; // column 10 of the MS750 matrix
            end
            reset=0;
            wait(dut.machine.address=='h804 || dut.machine.address=='h805);
            wait(dut.machine.address=='h831 || dut.machine.address=='h803 ||
                 dut.machine.address=='h806 || dut.machine.address=='h80b);
            if($test$plusargs("warm")) begin
                if(dut.machine.address!='h831 || dut.machine.pc!='h400 ||
                   dut.machine.cpu.scratch[38]!='h200)
                    $fatal(1,"warm %h PC %h SP %h",dut.machine.address,dut.machine.pc,dut.machine.cpu.scratch[38]);
                $display("PASS warm restart at 400 with SP 200");
            end else begin
                if(dut.machine.address!==($test$plusargs("rb") ? 'h806 : 'h803))
                    $fatal(1,"wrong fallback after RPB search");
                $display("PASS empty memory restart fallback %h",dut.machine.address);
            end
            $finish;
        end
        if(ram_test) for(integer setting=0;setting<8;setting++) begin
            dut.hps_io.requested[12:10]=setting[2:0];
            repeat(3) @(negedge clk);
            if(dut.machine.installed_bytes!==((setting==0 ? 2 : setting==1 ? 1 : setting*2)<<20))
                $fatal(1,"RAM menu index %d",setting);
        end
        dut.hps_io.requested[16]=nofp;
        if(stress_test || $test$plusargs("slow")) dut.hps_io.requested[15:13]=1;
        if(large_memory) dut.hps_io.requested[12:10]=7;
        else if(medium_memory) dut.hps_io.requested[12:10]=4;
        repeat(3) @(negedge clk);
        reset=0;
        wait(!dut.reset);
        if(dut.machine.installed_bytes!==(large_memory ? 'he00000 : medium_memory ? 'h800000 : 'h200000))
            $fatal(1,"RAM size after reset");
        @(negedge clk);
        dut.hps_io.img_size=262144;dut.hps_io.img_mounted=1;
        @(negedge clk);
        dut.hps_io.img_size=159334400;dut.hps_io.img_mounted=2;
        @(negedge clk);
        if(dut.hps_io.iso || dut.hps_io.cdkit) begin
            dut.hps_io.img_size=dut.hps_io.cdkit ? dut.hps_io.kit_bytes : dut.hps_io.iso_bytes;
            dut.hps_io.img_mounted=16;
        end else begin
            dut.hps_io.img_readonly=1;dut.hps_io.img_mounted=4;
        end
        @(negedge clk);
        dut.hps_io.img_mounted=0;
        wait(n==$bits(PROMPT)/8);
        @(negedge clk);
        if(dut.machine.tape_mounted!==1 || dut.machine.disk.media!==3 ||
           dut.machine.disk.protection!==2) $fatal(1,"wrong drive selection");
        if(dut.terminal.paper[528]!==62 || dut.terminal.paper[529]!==62 ||
           dut.terminal.paper[530]!==62) $fatal(1,"missing video prompt");
`ifdef KA750_RDM
        if($test$plusargs("rdm")) begin
            if($test$plusargs("eckal")) begin
                if(!dut.hps_io.loaded) $fatal(1,"missing ECKAL tape");
                repeat(250000) @(negedge clk);
                command("B DDA0",1);
                wait(recent[39:0]=="ECKAL");
                if(beats!=256) $fatal(1,"ECKAL bootstrap ROM reads %d",beats);
                $fflush();
                wait(recent[143:0]=="End of Pass, ECKAL" || recent[23:0]==">>>");
                if(recent[23:0]==">>>" || npr_writes<5)
                    $fatal(1,"ECKAL stopped after %d NPR writes",npr_writes);
                $display("PASS ECKAL with %d NPR writes",npr_writes);
                $finish;
            end
            if($test$plusargs("eckaa")) begin
                if(!dut.hps_io.loaded) $fatal(1,"missing ECKAA tape");
                repeat(250000) @(negedge clk);
            end else command("D/G 0 12345678",5);
            for(integer attempt=0; attempt<2; attempt++) begin
                if(attempt==0) begin
                    rx=0; repeat(174*3) @(negedge clk);
                    rx=1; repeat(174) @(negedge clk);
                    rx=0; repeat(174*5) @(negedge clk);
                    rx=1;
                end else begin
                    dut.hps_io.key_event={~dut.hps_io.key_event[10],1'b1,9'h014};
                    repeat(4) @(negedge clk);
                    local_key(9'h023);
                    dut.hps_io.key_event={~dut.hps_io.key_event[10],1'b0,9'h014};
                end
                wait(recent[39:0]=="RDM> ");
                if($test$plusargs("eckaa")) begin
                    command("TE/C",1);
                    wait(recent[31:0]=="MIC>");
                    repeat(50000) @(negedge clk);
                    if(full_di) begin
                        // Only the DPM image performs the WH and PCS sweeps.
                        if(dut.tape_id===2) begin
                            check_wh_order=0;
                            initial_checks_done=1;
                            dpm_range('h01,'h92);
                        end else if(dut.tape_id===1) begin
                            dpm_range('h01,'he8);
                            if(!pattern_read || patch_writes!=8192 || !clock_span_seen || wh_reads<24)
                                $fatal(1,"incomplete DPM hardware sweeps");
                        end else $fatal(1,"unknown diagnostic cartridge");
                        if(failed_groups || skipped_groups) $fatal(1,"incomplete DI");
                        $display("PASS uninterrupted DI on cartridge %d",dut.tape_id);
                        break;
                    end
                    if(dut.tape_id===2) begin
                        check_wh_order=0;
                        initial_checks_done=1;
                        if(medium_memory) begin
                            // ECKAC V07.03 needs 7C for the array geometry.
                            dpm_range('h7c,'h88);
                            if(failed_groups || skipped_groups) $fatal(1,"incomplete L0016 array sweep");
                            $display("PASS MIC 7C-88 on 8 MiB KA750");
                            break;
                        end
                        dpm_range('h01,'h34);
                        if(failed_groups || skipped_groups) $fatal(1,"incomplete MIC prefix");
                        $display("PASS MIC 01-34 on current KA750");
                        break;
                    end
                    if(dut.tape_id!==1) $fatal(1,"wrong DPM label");
                    dpm_range('h01,'h35);
                    if(!pattern_read || patch_writes!=8192) $fatal(1,"PCS sweep %d",patch_writes);
                    if(!clock_span_seen || wh_reads<24) $fatal(1,"ECKAA WH reads %d",wh_reads);
                    initial_checks_done=1;
                    if(surveying) begin
                        // Keep 1F to 20 in the uninterrupted prefix above.
                        dpm_range('h36,'h50);
                        dpm_range('h51,'h64); dpm_range('h65,'h68);
                        dpm_range('h69,'h70); dpm_range('h71,'h7a); dpm_range('h7b,'h8e);
                        dpm_range('h8f,'h98); dpm_range('h99,'haa);
                        dpm_range('hab,'hce); dpm_range('hcf,'hdd);
                        dpm_range('hde,'he8);
                    end
                    if(failed_groups) $fatal(1,"DPM groups failed %d, skipped %d",failed_groups,skipped_groups);
                    if(!skipped_groups) $display("PASS requested DPM ranges on current KA750");
                    break;
                end
                command("SH/V",1);
                wait(recent[39:0]=="RDM> ");
                if(recent[159:0]!={"2/1/81 V=26",CRLF,CRLF,"RDM> "}) $fatal(1,"RDM version");
                command("RET",1);
                wait(recent[23:0]==">>>");
                command("E/G 0",1);
                wait(recent[23:0]==">>>");
                if(recent[103:0]!={"12345678",CRLF,">>>"}) $fatal(1,"lost R0");
            end
            if(!$test$plusargs("eckaa")) $display("PASS serial and keyboard Ctrl-D, firmware SH/V, RET and preserved R0");
            $finish;
        end
`endif
        dut.hps_io.img_size=0;dut.hps_io.img_mounted=1;
        @(negedge clk);
        if(dut.machine.tape_mounted!==0 || dut.machine.restarting!==0 ||
           dut.machine.disk.media!==3) $fatal(1,"eject reset or wrong drive");
        dut.hps_io.img_mounted=0;
        if($test$plusargs("notape")) begin
            dut.hps_io.requested[2:1]=slot[1:0];
            dut.hps_io.requested[4]=1;
            dut.hps_io.mgl_reset=1;
            repeat(4) @(negedge clk);
            dut.hps_io.mgl_reset=0;
            wait(dut.rd!=0);
            if(!dut.machine.pcs.enabled || dut.machine.tape_mounted || dut.rd!==2 ||
               dut.lba[1]!=0 || dut.hps_io.sectors!=0)
                $fatal(1,"empty slot boot request %h",dut.rd);
            $display("PASS Boot C reads DUA0 block zero with preloaded PCS and empty TU58");
            $finish;
        end
        if(stress_test) begin
            stress_program();
            $finish;
        end
        if(net_test) begin
`ifdef KA750_DEUNA
            if(vector_test) vector_program(); else network_test();
`else
            $fatal(1,"nettest requires a DEUNA build");
`endif
            $finish;
        end
        if(empty_test) begin
            command("",5);
            local_key('h5a);
            wait(n==$bits(PROMPT)/8+10);
            command("E/G 0",42);
            if(n!=EMPTY_LEN) $fatal(1,"incomplete register response after Return");
            $display("PASS serial and keyboard empty Return, fresh prompts and E/G 0");
            $finish;
        end
        if(ram_test) begin
            dut.hps_io.requested[12:10]=1;
            repeat(4) @(negedge clk);
            if(dut.machine.installed_bytes!=='he00000) $fatal(1,"live RAM size changed");
            command("D/P DFFFFC 12345678",5);
            command("E/P DFFFFC",42);
            command("E/P F20008",42);
            if(n!=RAM_LEN || ram['h1bffff][63:32]!==32'h12345678) $fatal(1,"high DDR alias");
            dut.hps_io.requested[0]=1;
            repeat(4) @(negedge clk);
            if(dut.machine.installed_bytes!=='h100000) $fatal(1,"RAM size after INIT");
            $display("PASS L0022 CSR2, last 14 MiB longword via serial console and deferred resize");
            $finish;
        end
        if(dut.hps_io.dbboot && !(direct && !$test$plusargs("dd"))) begin
            if((!flags && !direct) || !dut.hps_io.loaded || !dut.hps_io.disk || !$test$plusargs("dd"))
                $fatal(1,"DB boot requires +dd, +flags or +direct, +disk and +tape");
            dut.hps_io.img_size=0; dut.hps_io.img_mounted=2;
            @(negedge clk);
            dut.hps_io.img_readonly=0; dut.hps_io.img_size=174423040; dut.hps_io.img_mounted=8;
            @(negedge clk); dut.hps_io.img_mounted=0;
        end
        if(dut.hps_io.mba_test) begin
            dut.hps_io.img_size=124214272; dut.hps_io.img_mounted=8;
            @(negedge clk); dut.hps_io.img_mounted=0;
            command("D/P F28004 1",5);
            command("D/P F28400 11",5);
            command("D/P F28800 80000002",5);
            command("D/P F2800C 0",5);
            command("D/P F28010 FE00",5);
            command("D/P F28400 39",5);
            command("E/P F28008",42);
            command("S 400",21);
            command("E/G 5",42);
            if(n!=M || dut.hps_io.sectors!=1 || ram[128][31:0]!==32'h5509d0)
                $fatal(1,"DBA0 DMA execution");
            $display("PASS DBA0 RM80 sector through RH750 map, DDR and console START");
            $finish;
        end
        if(accs_test) begin
            // A pending F12 change must not affect a live instruction.
            dut.hps_io.requested[16]=!nofp;
            command("D/P 200 5828DB",5);
            command("S 200",21);
            command("E/G 8",42);
            if(n!=ACCS_LEN || fp_reads!=0) $fatal(1,"ACCS console execution");
            $display("PASS MiSTer MFPR ACCS via serial console, R8=%s",accs_bit);
            $finish;
        end
        if(fp_test) begin
            command("D/G 0 300",5);
            command("D/G 2 4080",5);
            command("D/G 3 40000",5);
            command("D/G 4 4100",5);
            command("D/G 5 0",5);
            command("D/P 200 56545261",5);
            command("D/P 204 44565462",5);
            command("D/P 208 54465654",5);
            command("D/P 20C 58567656",5);
            command("D/P 210 6B585856",5);
            command("D/P 214 5A6E5A58",5);
            command("D/P 218 1008615A",5);
            command("D/P 21C 70086280",5);
            command("D/P 220 A00841",5);
            command("D/P 224 58",5);
            command("S 200",21);
            command("E/G 6",42);
            command("E/G 7",42);
            command("E/G A",42);
            if(ram[96]!==64'h4100) $fatal(1,"FP modify DDR %h",ram[96]);
            if(n!=FP_LEN || fp_reads!=FP_COUNT) $fatal(1,"FP console execution, reads %d",fp_reads);
            $display("PASS MiSTer FP750 ADDD3 SUBD2 MULF2 DIVF2 CVTDF CVTFD CVTRDL CVTLD via serial console, DDR and HALT");
            $finish;
        end
        command("D/P 200 5507D0",5);
        command("S 200",21);
        if($test$plusargs("keyboard")) begin
            // Type e/g 5, including a key-up after every character. DEC
            // console firmware folds to upper case and echoes on TX.
            local_key('h24); local_key('h4a); local_key('h34);
            local_key('h29); local_key('h2e); local_key('h5a);
            while(n<N) @(negedge clk);
            $display("PASS local keyboard E/G 5 after serial deposit and START");
        end else command("E/G 5",42);
        if(n!=N || ram[64][31:0]!==32'h5507d0) $fatal(1,"console execution");
        $display("PASS MiSTer DDR stalls, three drives, paper prompt, serial deposit, START and R5 examine");
        begin
            dut.hps_io.img_size=262144;dut.hps_io.img_mounted=1;
            @(negedge clk);
            dut.hps_io.img_mounted=0;
            @(negedge clk);
            if(!dut.machine.tape_mounted) $fatal(1,"TU58 remount missed clock edge");
            if(reboot) begin
                command("D/P 200 F028FDA",5);
                command("D/P 204 230000",5);
                command("S 200",3);
            end else begin
                if(direct && auto_boot) dut.hps_io.requested[2:1]=slot[1:0];
                dut.hps_io.requested[4]=auto_boot;
                // MGL reset drives BUTTON2 after the last mount. Exercise
                // this route on both automatic disk boots.
                if(direct && auto_boot) dut.hps_io.mgl_reset=1;
                else dut.hps_io.requested[0]=1;
                repeat(4) @(negedge clk);
                if(!dut.cpu_reset || !dut.machine.tape_mounted)
                    $fatal(1,"CPU reset or mounted cartridge lost");
                dut.hps_io.mgl_reset=0;
                dut.hps_io.requested[0]=0;
                if(!auto_boot) begin
                    wait(n==N+$bits(PROMPT)/8);
                    if(named) begin
                        dut.hps_io.requested[2:1]=~slot[1:0];
                        command("B ZZA0",11);
                        command("B DDE0",11);
                        command(boot_line,3);
                    end else if(direct) command(direct_command,3);
                    else if(flags) command("B/800",3);
                    else command("B",3);
                end
            end
            while(!(dut.machine.address=='h831 && dut.machine.cpu.commit)) @(negedge clk);
            if(beats!=256 || dut.machine.pc!==('hfa02+256*slot) ||
               dut.machine.cpu.scratch[38]!=='h200 || dut.machine.cpu.scratch[29]!==(flags ? 'h800 : 0))
                $fatal(1,"boot handoff %d PC %h SP %h R5 %h",beats,dut.machine.pc,
                       dut.machine.cpu.scratch[38],dut.machine.cpu.scratch[29]);
            if(direct) begin
                if(headers!==(auto_boot ? 0 : 2+2*slot) || dut.machine.cpu.scratch[25]!=='hf28000 ||
                   dut.machine.cpu.scratch[26]!=='hffe000 || dut.machine.cpu.scratch[27]!==(dut.hps_io.boot_dua1 ? 1 : 0))
                    $fatal(1,"direct slot %d headers %d R1 %h R2 %h R3 %h",slot,headers,
                         dut.machine.cpu.scratch[25],dut.machine.cpu.scratch[26],dut.machine.cpu.scratch[27]);
                $display("PASS direct slot %d, automatic %b",slot,auto_boot);
            end
            if(named) begin
                if(headers!=12+2*slot || dut.machine.cpu.scratch[25]!=='hf28000+slot*8192 ||
                   dut.machine.cpu.scratch[26]!=='hffe000-slot*262144 ||
                   dut.machine.cpu.scratch[27]!==(slot<2 ? slot : slot==2 ? 10 : 15))
                    $fatal(1,"slot %d headers %d R1 %h R2 %h R3 %h",slot,headers,
                         dut.machine.cpu.scratch[25],dut.machine.cpu.scratch[26],dut.machine.cpu.scratch[27]);
                $display("PASS explicit %s after ?33 and ?34 with opposite selector",boot_line);
            end
            for(integer i=0;i<128;i=i+1)
                if(ram['h1f40+i]!==expected[i]) $fatal(1,"ROM copy beat %d",i);
            for(integer i=0;i<496;i=i+1)
                if(dut.machine.ubi_map.entries[i]!==('h40000+i)) $fatal(1,"MAP %d",i);
            if(!$test$plusargs("dd")) begin
                while(!(dut.machine.pc==('hfa07+slot*256) && dut.machine.address=='h310 && dut.machine.cpu.commit &&
                        dut.machine.cpu.scratch[29]==7)) @(negedge clk);
            end
            $display("PASS boot ROM copy, UNIBUS map, stack and flags %h",flags ? 32'h800 : 0);
        end
        if($test$plusargs("dd")) begin
            wait(dut.rd!=0);
            if(dut.rd!==1 || dut.lba[0]!==6 || dut.count[0]!==0 || dut.wr!==0 || n!=N+boot_length)
                $fatal(1,"DD directory request %b LBA %d serial %d",dut.rd,dut.lba[0],n);
            $display("PASS DD bootstrap requested TU58 directory block 6 at board serial rates");
            if(dut.hps_io.loaded) begin
                if(direct) begin
                    // The DB and DU ROMs call the common PCS loader,
                    // then issue a disk read without BOOT58 or a command file.
                    wait(dut.rd[dut.hps_io.boot_unit]);
                    if(!dut.machine.pcs.enabled || dut.hps_io.sectors!=69 ||
                       dut.lba[dut.hps_io.boot_unit]!=0 || dut.hps_io.boot_reads!=0)
                        $fatal(1,"expected PCS and disk block zero after 69 TU58 reads");
                    $display("PASS direct PCS load and block zero on %s",dut.hps_io.boot_dua1 ? "DUA1" : dut.hps_io.dbboot ? "DBA0" : "DUA0");
                end else begin
                    if(flags) begin
                        wait(recent[55:0]=="BOOT58>");
                        if(!dut.machine.pcs.enabled || dut.hps_io.reads!=0 || dut.hps_io.sectors!=93)
                            $fatal(1,"unexpected PCS or disk state at BOOT58>");
                        $display("PASS B/800 reached BOOT58> after %d sectors",dut.hps_io.sectors);
                        // Private media replay. CON03 supplies VMB, absent
                        // from the CD root. R5 bit 3 requests block boot.
                        if($test$plusargs("ultrix")) begin
                            if(!dut.hps_io.iso || !dut.hps_io.disk || dut.hps_io.dbboot)
                                $fatal(1,"Ultrix requires +iso +disk on DUA1");
                            boot58_line("D/G 0 11");
                            boot58_line("D/G 1 FFE000");
                            boot58_line("D/G 2 3F468");
                            boot58_line("D/G 3 1");
                            boot58_line("D/G 4 0");
                            boot58_line("D/G 5 8");
                            boot58_line("D/G E 200");
                            boot58_line("LOAD VMB.EXE/START:200");
                            repeat(20000) @(negedge clk);
                            command("START 200",1);
                            wait(recent[79:0]=="Ultrixboot" || recent[23:0]==">>>");
                            if(recent[23:0]==">>>" || !dut.hps_io.boot_reads || dut.hps_io.sectors!=154)
                                $fatal(1,"Ultrix secondary bootstrap failed");
                            $display("PASS TU58 VMB loaded Ultrixboot from DUA1");
                            $finish;
                        end
                        if(!dut.hps_io.dbboot) $finish;
                        repeat(20000) @(negedge clk);
                        command("@DB0BOO.CMD",1);
                    end
                    wait(dut.hps_io.sectors==(dut.hps_io.dbboot ? 157 : 159));
                    while(!(dut.machine.pc=='h200 && dut.machine.cpu.native && dut.machine.cpu.commit))
                        @(negedge clk);
                    if(!dut.machine.pcs.enabled || dut.machine.cpu.scratch[24]!==(dut.hps_io.dbboot ? 0 : 'h11) ||
                       dut.machine.cpu.scratch[25]!==(dut.hps_io.dbboot ? 'hf28000 : 'hffe000) || dut.machine.cpu.scratch[38]!=='h200)
                        $fatal(1,"CON03 PCS or VMB arguments");
                    for(integer i=0;i<57*512;i=i+1)
                        if(ram[('h200+i)>>3][8*(i%8)+:8]!==dut.hps_io.tape[215*512+i])
                            $fatal(1,"VMB byte %d",i);
                    $display("PASS CON03 through PCS, %s and VMB entry at board clock ratios",
                             dut.hps_io.dbboot ? "DB0BOO.CMD" : "DUABOO.CMD");
                end
                if(dut.hps_io.disk) begin
                    // A valid time-of-year clock lets installed VMS bypass
                    // the date question. Never bypass it in an installer.
                    wait(recent=="PLEASE ENTER DATE AN" ||
                         (login && recent[111:0]=="job terminated"));
                    if(!banner || dut.hps_io.boot_reads==0 || (direct && dut.hps_io.sectors!=69)) $fatal(1,"missing disk bootstrap");
                    $display("PASS VAX/VMS startup after %d %s reads",dut.hps_io.boot_reads, dut.hps_io.boot_dua1 ? "DUA1" : dut.hps_io.dbboot ? "DBA0" : "DUA0");
                    if(installing) begin
                        if(dut.hps_io.cdkit) install_cd();
                        else install_kit();
                    end else if(login) begin
                        if(recent=="PLEASE ENTER DATE AN") begin
                            if($test$plusargs("rtc")) $fatal(1,"unexpected installed VMS time prompt");
                            wait(recent[63:0]=="HH:MM)  ");
                            repeat(30000) @(negedge clk);
                            if($test$plusargs("vms552date")) command("27-DEC-2026 12:20",1);
                            else command("25-DEC-1989 12:20",1);
                            wait(recent[111:0]=="job terminated");
                        end
                        repeat(4000000) @(negedge clk);
                        if($test$plusargs("keyboard")) local_key('h5a);
                        else command("",1);
                        wait(recent[71:0]=="Username:");
                        if(dut.hps_io.writes==0) $fatal(1,"no system disk writes");
                        $display("PASS installed VMS console login prompt, disk writes %d readbacks %d",
                                 dut.hps_io.writes,dut.hps_io.readbacks);
                    end
                end
            end
        end
        $finish;
    end
endmodule
