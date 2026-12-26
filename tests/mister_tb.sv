// Clock and HPS boundary models. Everything inside emu is production RTL.
module pll(input wire refclk,rst, output wire outclk_0,outclk_1,locked);
    assign outclk_1=refclk;
    assign outclk_0=refclk;
    assign locked=!rst;
endmodule
module hps_io #(parameter CONF_STR="",VDNUM=3,WIDE=0,BLKSZ=2)(
    input wire clk_sys,ioctl_wait,
    input wire [15:0] status_menumask,
    inout wire [45:0] HPS_BUS,
    output wire [1:0] buttons,
    output reg [127:0] status=0,
    output reg [10:0] ps2_key=0,
    output reg [2:0] img_mounted=0,
    output reg [63:0] img_size=0,
    output reg img_readonly=0,
    input wire [31:0] sd_lba[3],
    input wire [5:0] sd_blk_cnt[3],
    input wire [2:0] sd_rd,sd_wr,
    output wire [2:0] sd_ack,
    output wire sd_buff_wr,
    output wire [7:0] sd_buff_dout,
    input wire [7:0] sd_buff_din[3],
    output wire [13:0] sd_buff_addr
);
    assign buttons=0;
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
    integer disk=0,reads=0;
    reg [7:0] sector[0:511];
    reg disk_active=0;
    // The installed-system regression may modify the guest filesystem.
    // Retain those sectors only in this simulation. The host file stays rb.
    reg [4095:0] overlay[int unsigned];
    reg [4095:0] transfer;
    reg receiving=0, sample_byte=0;
    reg [31:0] write_lba;
    integer writes=0, readbacks=0;
    wire installed=$test$plusargs("login");
    string disk_path;
    initial if($value$plusargs("disk=%s",disk_path)) begin
        disk=$fopen(disk_path,"rb");
        if(!disk || $fseek(disk,0,2)!=0 || $ftell(disk)!=159334400)
            $fatal(1,"expected a raw RD54 image");
    end
    assign sd_ack={1'b0,disk_active,sending && !disk_active};
    assign sd_buff_wr=sending && !receiving;
    assign sd_buff_dout=disk_active ? sector[offset] : tape[{block_no,offset}];
    assign sd_buff_addr={5'b0,offset};
    // CON03 directory, PCSLOD, PCS750, BOOT58, DUABOO.CMD and VMB.
    wire [31:0] expected_lba=sectors<4 ? 6+sectors :
        sectors<43 ? 174+sectors-4 : sectors<47 ? 6+sectors-43 :
        sectors<69 ? 152+sectors-47 : sectors==69 ? 0 :
        sectors<93 ? 10+sectors-70 : sectors<97 ? 6+sectors-93 :
        sectors==97 ? 272 : sectors<102 ? 6+sectors-98 : 215+sectors-102;
    always @(posedge clk_sys) if(loaded) begin
        if(sd_wr[0] || sd_wr[2] || sd_rd[2] || (sd_wr[1] && !installed))
            $fatal(1,"unexpected write or DUA1 request");
        if(receiving) begin
            // The core has a registered RAM port. Sample on the second
            // clock at each address and drop ACK after all 512 bytes.
            sample_byte<=!sample_byte;
            if(sample_byte) begin
                transfer[8*offset+:8]=sd_buff_din[1];
                offset<=offset+1'd1;
                if(&offset) begin
                    overlay[write_lba]=transfer;
                    writes<=writes+1;
                    receiving<=0;
                    disk_active<=0;
                end
            end
        end else if(sending) begin
            offset<=offset+1'd1;
            if(&offset) begin sending<=0;disk_active<=0;end
        end else if(sd_wr[1]) begin
            if(!disk || sd_lba[1]>=311200 || sd_blk_cnt[1]!=0 || |sd_rd)
                $fatal(1,"invalid DUA0 write LBN %h",sd_lba[1]);
            write_lba<=sd_lba[1];
            receiving<=1;
            disk_active<=1;
        end else if(sd_rd[1]) begin
            if(!disk || sd_lba[1]>=311200 || sd_blk_cnt[1]!=0)
                $fatal(1,"invalid DUA0 read LBN %h",sd_lba[1]);
            if(overlay.exists(sd_lba[1])) begin
                for(integer i=0;i<512;i=i+1) sector[i]=overlay[sd_lba[1]][8*i+:8];
                readbacks<=readbacks+1;
            end else if($fseek(disk,sd_lba[1]*512,0)!=0 || $fread(sector,disk)!=512)
                $fatal(1,"short DUA0 read LBN %h",sd_lba[1]);
            reads<=reads+1;
            sending<=1;
            disk_active<=1;
        end else if(sd_rd[0]) begin
            if(sd_lba[0]!==expected_lba || sd_blk_cnt[0]!==0 || sectors>=159)
                $fatal(1,"CON03 request %d LBA %d expected %d",sectors,sd_lba[0],expected_lba);
            block_no<=sd_lba[0][8:0];
            sending<=1;
            sectors<=sectors+1;
            if(sectors==0 || sectors==43 || sectors==69 || sectors==97 || sectors==102)
                $display("CON03 sector %d LBA %d",sectors,sd_lba[0]);
        end
    end
endmodule
module mister_tb;
    reg clk=0,reset=1,rx=1;
    always #1 clk=~clk;
    longint cycle=0;
    integer beats=0,delay_count=0,n=0;
    wire login=$test$plusargs("login");
    wire busy=cycle%7<3;
    wire [28:0] addr;
    wire [7:0] be,burst;
    wire [63:0] data;
    wire rd,wr,tx;
    reg [63:0] ram[0:262143];
    reg [63:0] expected[0:127];
    reg [17:0] last_read;
    emu #(.VIDEO_BIT_CLOCKS(174)) dut(.CLK_50M(clk),.RESET(reset),.OSD_STATUS(1'b0),.UART_RXD(rx),.UART_TXD(tx),
        .DDRAM_BUSY(busy),.DDRAM_ADDR(addr),.DDRAM_BE(be),.DDRAM_BURSTCNT(burst),
        .DDRAM_DIN(data),.DDRAM_DOUT(ram[last_read]),.DDRAM_DOUT_READY(delay_count==1),
        .DDRAM_RD(rd),.DDRAM_WE(wr));
    localparam CRLF=16'h0d0a;
    localparam PROMPT={CRLF,"%%",CRLF,CRLF,"00000000  16",CRLF,">>>"};
    localparam TEXT={PROMPT,"D/P 200 5507D0",CRLF,">>>","S 200",CRLF,CRLF,"00000204  06",CRLF,">>>",
                     "E/G 5",CRLF,"      G      00000005      00000007",CRLF,">>>"};
    localparam BOOT={PROMPT,"B",CRLF,"%%",CRLF,"@"};
    localparam FLAGS={PROMPT,"B/800",CRLF,"%%",CRLF,"@"};
    localparam F=$bits(FLAGS)/8;
    wire flags=$test$plusargs("flags");
    // MTPR #0F02,#23 from RAM must reach DD with no external reset.
    localparam REBOOT={"D/P 200 F028FDA",CRLF,">>>","D/P 204 230000",CRLF,">>>",
                       "S 200",CRLF,CRLF,"%%",CRLF,"@"};
    localparam R=$bits(REBOOT)/8;
    wire reboot=$test$plusargs("reboot");
    wire [31:0] boot_length=reboot ? R : auto_boot ? A : flags ? F : B;
    localparam AUTO_BOOT={CRLF,"%%",CRLF,CRLF,"%%",CRLF,"@"};
    localparam A=$bits(AUTO_BOOT)/8;
    wire auto_boot=$test$plusargs("auto");
    localparam B=$bits(BOOT)/8;
    localparam N=$bits(TEXT)/8;
    reg [159:0] recent=0;
    reg banner=0;
    reg stalled=0;
    reg [100:0] previous;
    always @(posedge clk) begin
        cycle<=cycle+1;
        if(cycle>(login ? 64'd3000000000 : dut.hps_io.loaded ? 800000000 : 10000000)) $fatal(1,"timeout at %h, serial count %d",dut.machine.address,n);
        if(delay_count!=0) delay_count<=delay_count-1;
        if(stalled && {addr,be,data}!==previous) $fatal(1,"unstable DDR write");
        stalled<=wr && busy;
        previous<={addr,be,data};
        if((wr || rd) && !busy) begin
            if(rd===wr || burst!==1 || addr[28:18]!==11'h180 || delay_count!=0)
                $fatal(1,"DDR address/command %h",addr);
            if(rd) begin last_read<=addr[17:0];delay_count<=5;end
            else for(integer i=0;i<8;i=i+1) if(be[i]) ram[addr[17:0]][8*i+:8]<=data[8*i+:8];
        end
        if(dut.machine.boot_selected && dut.machine.memory_request && dut.machine.memory_ready) begin
            if(dut.machine.memory_write || dut.machine.memory_address!=='hf20400+4*beats)
                $fatal(1,"unexpected boot ROM access %h",dut.machine.memory_address);
            beats<=beats+1;
        end
        if(dut.terminal.valid) begin
            recent<={recent[151:0],dut.terminal.raw};
            if(recent[119:0]=="VAX/VMS Version") banner<=1;
            if(n>=N+boot_length && dut.hps_io.loaded) $write("%c",dut.terminal.raw);
            else if(n>=N) begin
                if(reboot ? (n>=N+R || dut.terminal.raw!==REBOOT[8*(N+R-1-n)+:8]) :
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
    initial begin
        @(negedge clk);
        if(login && (!$test$plusargs("dd") || !dut.hps_io.loaded || !dut.hps_io.disk || flags))
            $fatal(1,"login requires +dd +tape and +disk without +flags");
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
            if($test$plusargs("warm")) ram[0]=64'h0000040000000000;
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
        reset=0;
        wait(!dut.reset);
        @(negedge clk);
        dut.hps_io.img_size=262144;dut.hps_io.img_mounted=1;
        @(negedge clk);
        dut.hps_io.img_size=159334400;dut.hps_io.img_mounted=2;
        @(negedge clk);
        dut.hps_io.img_readonly=1;dut.hps_io.img_mounted=4;
        @(negedge clk);
        dut.hps_io.img_mounted=0;
        wait(n==$bits(PROMPT)/8);
        @(negedge clk);
        if(dut.machine.tape_mounted!==1 || dut.machine.disk.media!==3 ||
           dut.machine.disk.protection!==2) $fatal(1,"wrong drive selection");
        if(dut.terminal.paper[528]!==62 || dut.terminal.paper[529]!==62 ||
           dut.terminal.paper[530]!==62) $fatal(1,"missing video prompt");
        dut.hps_io.img_size=0;dut.hps_io.img_mounted=1;
        @(negedge clk);
        if(dut.machine.tape_mounted!==0 || dut.machine.restarting!==0 ||
           dut.machine.disk.media!==3) $fatal(1,"eject reset or wrong drive");
        dut.hps_io.img_mounted=0;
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
                dut.hps_io.requested[4]=auto_boot;
                dut.hps_io.requested[0]=1;
                repeat(4) @(negedge clk);
                dut.hps_io.requested[0]=0;
                if(!auto_boot) begin
                    wait(n==N+$bits(PROMPT)/8);
                    if(flags) command("B/800",3);
                    else command("B",3);
                end
            end
            while(!(dut.machine.address=='h831 && dut.machine.cpu.commit)) @(negedge clk);
            if(beats!=256 || dut.machine.pc!=='hfa02 ||
               dut.machine.cpu.scratch[38]!=='h200 || dut.machine.cpu.scratch[29]!==(flags ? 'h800 : 0))
                $fatal(1,"boot handoff %d PC %h SP %h R5 %h",beats,dut.machine.pc,
                       dut.machine.cpu.scratch[38],dut.machine.cpu.scratch[29]);
            for(integer i=0;i<128;i=i+1)
                if(ram['h1f40+i]!==expected[i]) $fatal(1,"ROM copy beat %d",i);
            for(integer i=0;i<496;i=i+1)
                if(dut.machine.ubi_map.entries[i]!==('h40000+i)) $fatal(1,"MAP %d",i);
            if(!$test$plusargs("dd")) begin
                while(!(dut.machine.pc=='hfa07 && dut.machine.address=='h310 && dut.machine.cpu.commit &&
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
                if(flags) begin
                    wait(recent[55:0]=="BOOT58>");
                    if(!dut.machine.pcs.enabled || dut.hps_io.reads!=0 || dut.hps_io.sectors!=93)
                        $fatal(1,"unexpected PCS or disk state at BOOT58>");
                    $display("PASS B/800 reached BOOT58> after %d sectors",dut.hps_io.sectors);
                    $finish;
                end
                wait(dut.hps_io.sectors==159);
                while(!(dut.machine.pc=='h200 && dut.machine.cpu.native && dut.machine.cpu.commit))
                    @(negedge clk);
                if(!dut.machine.pcs.enabled || dut.machine.cpu.scratch[24]!=='h11 ||
                   dut.machine.cpu.scratch[25]!=='hffe000 || dut.machine.cpu.scratch[38]!=='h200)
                    $fatal(1,"CON03 PCS or VMB arguments");
                for(integer i=0;i<57*512;i=i+1)
                    if(ram[('h200+i)>>3][8*(i%8)+:8]!==dut.hps_io.tape[215*512+i])
                        $fatal(1,"VMB byte %d",i);
                $display("PASS CON03 through PCS, DUABOO.CMD and VMB entry at board clock ratios");
                if(dut.hps_io.disk) begin
                    wait(recent=="PLEASE ENTER DATE AN");
                    if(!banner || dut.hps_io.reads==0) $fatal(1,"missing disk bootstrap");
                    $display("PASS VAX/VMS date prompt after %d DUA0 reads",dut.hps_io.reads);
                    if(login) begin
                        wait(recent[63:0]=="HH:MM)  ");
                        repeat(30000) @(negedge clk);
                        command("25-DEC-1989 12:20",1);
                        wait(recent[111:0]=="job terminated");
                        repeat(4000000) @(negedge clk);
                        if($test$plusargs("keyboard")) local_key('h5a);
                        else command("",1);
                        wait(recent[71:0]=="Username:");
                        if(dut.hps_io.writes==0) $fatal(1,"no system disk writes");
                        $display("PASS installed VMS console login prompt, DUA0 writes %d readbacks %d",
                                 dut.hps_io.writes,dut.hps_io.readbacks);
                    end
                end
            end
        end
        $finish;
    end
endmodule
