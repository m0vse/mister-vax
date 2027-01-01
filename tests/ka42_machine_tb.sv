`timescale 1ns/1ps
// Exercise the same machine wrapper as MiSTer with a stalled DDR port.
module ka42_machine_tb #(parameter bit LOCAL_CONSOLE=0, SCREEN=0);
    bit clk,download,loader_wr,valid;
    bit reset=1;
    reg [26:0] loader_addr;
`ifdef KA42_SPX_DDR
    localparam ROM_LEN=524288;
    wire video_mem=ddr_addr>=29'h6280000 && ddr_addr<29'h6300000;
    wire [7:0] burstcount,s_be,s_index;
    wire [63:0] cpu_out,s_dout;
    wire [18:0] s_addr;
    wire s_rd,s_wr,s_busy,s_valid;
    wire [23:0] s_colour;
    wire [10:0] sx,sy;
    bit [7:0] remaining;
    bit [22:0] burst_ptr;
`elsif KA42_GPX
    localparam ROM_LEN=458752;
    wire video_mem=ddr_addr[28:18]==11'h18a;
    wire [7:0] burstcount;
    wire [63:0] cpu_out,g_dout;
    wire [17:0] g_addr;
    wire g_rd,g_wr,g_busy,g_valid;
    wire [8:0] g_index;
    wire [23:0] g_colour;
    wire [10:0] g_origin;
    wire [15:0] g_command,g_cx,g_cy;
    wire [511:0] g_sprite;
    bit [7:0] remaining;
    bit [22:0] burst_ptr;
`else
    localparam ROM_LEN=393216;
    wire video_mem=0;
`endif
    reg [7:0] firmware[0:ROM_LEN-1];
    reg [63:0] mem[0:4980735],ddr_data;
    bit expect_limit=0;
    integer ram_mb=16;
    wire [2:0] memory_code=3'(ram_mb/4-1);
    wire upper=ddr_addr[28:21]==8'h32;
    wire [22:0] host_index=video_mem ? 23'd4456448+{4'b0,ddr_addr[18:0]} : upper ? 23'd2359296+{2'b0,ddr_addr[20:0]} : {1'b0,ddr_addr[21:0]};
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
    bit scb_test,scb_dma,scb_irq,scb_report;
    bit [143:0] scb_text;
    bit mono_report,mono_irq,mono_status;
    integer cursor_loads=0;
    always @(posedge clk) begin
        if (banner=="F...E...D...") mono_report<=1;
        if (dut.advance && dut.irq_ack && dut.src==3 && dut.level==20) mono_irq<=1;
        if (dut.advance && dut.mem_valid && dut.mem_write && dut.va==32'h200f003c)
            cursor_loads<=cursor_loads+1;
    end
    wire b_rd,b_wr;
    wire [31:0] b_lba;
    bit b_ack;
    bit [8:0] b_addr;
    // Blank read-only DKB0. A request for disk data uses the same HPS
    // byte bus as DKA0, which is absent in this configuration.
    always @(posedge clk) if (scb_test) begin
        if (b_wr || rd || wr) $fatal(1,"unexpected disk transaction");
        if (b_rd && !b_ack) begin
            if (b_lba>=32768) $fatal(1,"DKB0 range");
            b_ack<=1;
            b_addr<=0;
        end else if (b_ack) begin
            b_addr<=b_addr+1'b1;
            if (&b_addr) b_ack<=0;
        end
        if (dut.advance && dut.board.b_dma && dut.board.b_ready) scb_dma<=1;
        if (dut.advance && dut.board.scsi_irq[0]) scb_irq<=1;
        if (dut.tx_valid) scb_text<={scb_text[135:0],dut.tx_data};
        if (scb_text=="MONO     0000.0001") mono_status<=1;
        if (scb_text=="SCSI-B   0101.0001") scb_report<=1;
    end
    wire [71:0] command=scb_test ? {32'd0,8'h0d,"05 T"} : {8'h0d,"0AKD 2/B"};
    bit auto_test;
    // With no disk on A and blank NVRAM the ROM may ask for a boot
    // device before it accepts console commands. Cancel that prompt.
    integer boot_question=-1;
    bit cancelled;
    wire cancel_boot=boot_question>=0 && !cancelled && steps>boot_question+20000;
    wire rx_valid=!auto_test && (cancel_boot || (sent<(scb_test ? 5 : 9) && prompt>=0 && steps>prompt+20000*(1+sent)) ||
                  (sent==9 && shell>=0 && steps>shell+3000000));
    bit saw_root,saw_shell,saw_dz,saw_selftests,saw_timer,saw_scsi,saw_lan;
    always @(posedge clk) begin
        if (rx_valid && take) begin
            if (cancel_boot) cancelled<=1;
            else sent<=sent+1;
        end
        if (banner[31:0]=="?>>>") begin
            if (boot_question<0) boot_question<=steps;
        end else if (banner[23:0]==">>>" && prompt<0) prompt<=steps;
        if (banner[31:0]=="C...") saw_dz<=1;
        if (banner=="B...A...9...") saw_selftests<=1;
        if (banner[63:0]=="9...8...") saw_timer<=1;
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
    bit saw_burst, saw_low_init;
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
    bit pixel;
    bit [10:0] key;
    wire [7:0] origin,lk_data,cpu_be;
    wire [15:0] cx,cy,cmd;
    wire [511:0] sprite;
    wire [23:0] rgb;
    wire [28:0] cpu_addr;
    wire hs,vs,de,frame_toggle,underrun,lk_valid,key_cmd;
    wire cpu_rd,cpu_wr,cpu_busy,cpu_valid;
    if (SCREEN) begin : display
        ka42_keys keyboard(.clk(clk),.reset(!loaded),.osd(1'b0),.key(key),
            .command_valid(key_cmd),.command(dut.tx_data),.valid(lk_valid),.data(lk_data),.take(take));
`ifdef KA42_SPX_DDR
        ka42_spx_video scan(.clk(clk),.pixel(pixel),.reset(reset),.enable(loaded && !download),
            .origin(origin),.sx(sx),.sy(sy),.colour(s_colour),.s_index(s_index),
            .cpu_out(cpu_out),.s_dout(s_dout),.s_addr(s_addr),.s_rd(s_rd),.s_wr(s_wr),
            .s_busy(s_busy),.s_valid(s_valid),.s_be(s_be),
            .burstcount(burstcount),.dout(ddr_out),.cpu_rd(cpu_rd),
`elsif KA42_GPX
        ka42_gpx_video scan(.clk(clk),.pixel(pixel),.reset(reset),.enable(loaded && !download),
            .origin(g_origin),.command(g_command),.cx(g_cx),.cy(g_cy),.sprite(g_sprite),
            .cpu_out(cpu_out),.g_dout(g_dout),.g_addr(g_addr),.g_rd(g_rd),.g_wr(g_wr),
            .g_busy(g_busy),.g_valid(g_valid),.g_index(g_index),.g_colour(g_colour),
            .burstcount(burstcount),.dout(ddr_out),.cpu_rd(cpu_rd),
`else
        ka42_mono scan(.clk(clk),.pixel(pixel),.reset(reset),.enable(loaded && !download),
            .origin(origin),.command(cmd),.cx(cx),.cy(cy),.sprite(sprite),.cpu_rd(cpu_rd),
`endif
            .cpu_wr(cpu_wr),.cpu_addr(cpu_addr),.cpu_be(cpu_be),.cpu_busy(cpu_busy),.cpu_valid(cpu_valid),
            .busy(busy),.valid(valid),.data(ddr_data),.rd(ddr_rd),.wr(ddr_we),.addr(ddr_addr),
            .be(be),.hs(hs),.vs(vs),.de(de),.rgb(rgb),.frame_toggle(frame_toggle),.underrun(underrun));
        always @(posedge clk) begin
            if (underrun && loaded && !download) $fatal(1,"scanout underrun at %h step %d",pc,steps);
            if (lk_valid && take) $display("LK201 %h",lk_data);
            if (dut.advance && dut.board.tx_valid && dut.board.tx_channel==1)
                $display("mouse command %h",dut.tx_data);
        end
    end else begin : serial
        assign cpu_busy=busy;
        assign cpu_valid=valid;
        assign ddr_rd=cpu_rd;
        assign ddr_we=cpu_wr;
        assign ddr_addr=cpu_addr;
        assign be=cpu_be;
        assign frame_toggle=0;
    end
    ka42_machine #(.LOCAL_CONSOLE(LOCAL_CONSOLE)) dut(
`ifdef KA42_SPX_DDR
        .s_pixel(pixel),.s_busy(s_busy),.s_valid(s_valid),.s_din(ddr_data),
        .s_index(s_index),.spx_rgb(s_colour),.spx_x(sx),.spx_y(sy),
        .s_addr(s_addr),.s_dout(s_dout),.s_be(s_be),.s_rd(s_rd),.s_wr(s_wr),.ddr_out(cpu_out),
`elsif KA42_GPX
        .g_pixel(pixel),.g_busy(g_busy),.g_valid(g_valid),.g_din(ddr_data),
        .g_index(g_index),.g_colour(g_colour),.g_rd(g_rd),.g_wr(g_wr),
        .g_addr(g_addr),.g_dout(g_dout),.g_origin(g_origin),.g_command(g_command),
        .g_cx(g_cx),.g_cy(g_cy),.g_sprite(g_sprite),.ddr_out(cpu_out),
`else
        .ddr_out(ddr_out),
`endif
        .memory_code(memory_code),.serial_valid(1'b0),.serial_data(8'd0),.monochrome(SCREEN),.mouse(25'd0),.frame_toggle(frame_toggle),
        .video_origin(origin),.cursor_command(cmd),.cursor_x(cx),.cursor_y(cy),.sprite(sprite),.keyboard_command(key_cmd),.autoboot(auto_test),.rtc(rtc),.watch_mode(2'd2),.nv_load(nv_load),
        .nv_index(nv_index),.nv_byte(nv_byte),
        .nv_changed(nv_changed),.nv_slot(nv_slot),.nv_value(nv_value),.net_enabled(1'b0),.clk(clk),.reset(reset || nv_loading),.download(download),
        .loader_wr(loader_wr),.loader_addr(loader_addr),
        .loader_data(firmware[loader_addr[18:0]]),.loader_wait(loader_wait),
        .b_sectors(scb_test ? 32'd32768 : 32'd0),.b_protect(1'b1),.b_ack(b_ack),
        .b_rd(b_rd),.b_wr(b_wr),.b_lba(b_lba),
        .panel_leds(panel_leds),.loaded(loaded),.media_changed(3'b0),.sectors(sectors),.protected_disk(1'b0),.secondary_protect(1'b1),.secondary_sectors(32'd0),.target(),
        .ack(ack),.buff_wr(b_ack || (ack && !writing)),.addr({3'b0,b_ack ? b_addr : addr}),.block_count(),.dout(dout),.din(din),
        .rd(rd),.wr(wr),.lba(lba),.take(take),
        .rx_valid(SCREEN ? lk_valid : rx_valid),.rx_data(SCREEN ? lk_data : cancel_boot ? 8'h03 : sent==9 ? 8'h0d : command[sent*8+:8]),.tx_busy(1'b0),.fault(fault),.pc(pc),
        .busy(cpu_busy),.valid(cpu_valid),.ddr_data(ddr_data),.ddr_rd(cpu_rd),
        .ddr_we(cpu_wr),.ddr_addr(cpu_addr),.be(cpu_be));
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
        if (fault && !expect_limit) $fatal(1,"board PC %h uPC %h VA %h step %d",pc,dut.cpu.upc,dut.va,steps);
        if (dut.board.lance.status[0] && dut.board.lance.station==48'h014200000002)
            saw_low_init<=1;
        if (dut.dma_hold) begin
            if (dut.mem_lock || dut.mem_valid || dut.cpu.retired)
                $fatal(1,"CPU active during LANCE bus grant");
            if (dut.dma && dut.advance) saw_burst<=1;
        end
`ifdef KA42_SPX_DDR
`define KA42_BURST_TEST
`elsif KA42_GPX
`define KA42_BURST_TEST
`endif
`ifdef KA42_BURST_TEST
`undef KA42_BURST_TEST
        valid<=0;
        if(read_delay!=0) read_delay<=read_delay-1'b1;
        else if(remaining!=0) begin
            valid<=1;
            ddr_data<=mem[burst_ptr];
            burst_ptr<=burst_ptr+1'b1;
            remaining<=remaining-1'b1;
        end
        if(!busy && ddr_rd) begin
            if(remaining!=0 || burstcount==0) $fatal(1,"DDR overlap or zero length");
            remaining<=burstcount;
            burst_ptr<=host_index;
            read_delay<=3;
        end
`else
        valid<=read_delay==1;
        if (read_delay!=0) read_delay<=read_delay-1'b1;
        if (ddr_rd && !busy) begin
            if (read_delay!=0) $fatal(1,"overlapping DDR reads");
            if (delay_read) read_delay<=6;
            else valid<=1;
        end
        if (!busy && ddr_rd) ddr_data<=mem[host_index];
`endif
        if (ddr_rd || ddr_we) begin
            if (upper && (ram_mb<=16 || ddr_addr[20:19]>memory_code[1:0]))
                $fatal(1,"upper memory range %h",ddr_addr);
            if (!video_mem && !upper && ({ddr_addr,3'b0} < 32'h30000000 || {ddr_addr,3'b0} >= 32'h31200000 || (ddr_addr[21:0]>=2228224+ROM_LEN/8 && ddr_addr[28:10]!=19'h188ff)))
                $fatal(1,"DDR range %h",ddr_addr);
            if (!busy && ddr_we)
                for (integer j=0;j<8;j++)
                    if (be[j]) mem[host_index][j*8+:8]<=ddr_out[j*8+:8];
        end
    end
    // KA42-A V1.3 writes the DZ summary at 2004070D, followed by
    // the pointer to its six status words and the number of entries.
    integer loop_count[0:3]='{default:0};
    always @(posedge clk) if (dut.advance && dut.board.dz.loop_rx)
        loop_count[dut.line]<=loop_count[dut.line]+1;

    function automatic [31:0] read_long(input [31:0] address);
        for (integer j=0;j<4;j++)
            read_long[j*8+:8]=mem[(address+j)>>3][((address+j)&7)*8+:8];
    endfunction

    wire dz_pointer_write=dut.advance && dut.mem_valid && dut.mem_write && pc==32'h20040717;
    task check_dz;
        reg [31:0] summary,table_addr,status;
        begin
            while (steps<100000000 && cycles<400000000 && !dz_pointer_write) tick();
            if (!dz_pointer_write) $fatal(1,"TEST C timeout PC %h",pc);
            summary=dut.va-4;
            table_addr=dut.wdata;
            if (summary>32'h00fffffc || table_addr>32'h00fffff0)
                $fatal(1,"DZ addresses %h %h",summary,table_addr);
            $display("DZ summary at %h = %h, line table at %h",summary,read_long(summary),table_addr);
            if (read_long(summary)!==(LOCAL_CONSOLE ? 32'h1 : 32'h4001))
                $fatal(1,"unexpected DZ summary");
            for (integer i=0;i<4;i++) begin
                status=read_long(table_addr+4*i);
                $display("DZ line %0d status %h loopback bytes %0d",i,status,loop_count[i]);
                if (i==3 && !LOCAL_CONSOLE) begin
                    if (status!==32'h4001 || loop_count[i]!=0) $fatal(1,"serial console line");
                end else if (status!==32'h1 || loop_count[i]!=277) $fatal(1,"DZ line %d",i);
            end
            // The ROM publishes the pointer before probing the devices.
            if (LOCAL_CONSOLE) begin
                while ((read_long(table_addr+16)==0 || read_long(table_addr+20)==0) &&
                       steps<60000000 && cycles<180000000) tick();
            end
            $display("LK201 %h VSXXX %h",read_long(table_addr+16),read_long(table_addr+20));
            if (LOCAL_CONSOLE && (read_long(table_addr+16)!=1 || read_long(table_addr+20)!='h12a0))
                $fatal(1,"workstation peripheral self-test");
            $display("PASS KA42-A TEST C local console %b",LOCAL_CONSOLE);
        end
    endtask
    task tick;
        begin
            if (SCREEN) begin
`ifdef KA42_SPX_DDR
                for (integer j=0;j<5;j++) begin
                    #1; pixel=1; if(j==0) clk=1;
                    #1; pixel=0; if(j==2) clk=0;
                end
`else
                #1; pixel=1; clk=1; #1; pixel=0; #1; pixel=1;
                #1; pixel=0; clk=0; #1; pixel=1; #1; pixel=0;
`endif
            end else begin #1 clk=1; #1 clk=0; #1; end
        end
    endtask
    task grab_screen(input string filename,input bit boot_screen,output bit prompt_seen);
        integer f,points,timeout,col,y,row,menu[-6:18],prompts[-6:18],title;
        reg [23:0] background;
        integer diag_pixels,diag_sum,arrow_count,arrow_sum;
        bit smoke;
        reg [7:0] bits;
        begin
            f=$fopen(filename,"wb");
`ifdef KA42_GPX
            $fwrite(f,"P6\n1024 864\n255\n");
`else
            $fwrite(f,"P4\n1024 864\n");
`endif
            smoke=$test$plusargs("gpx_smoke");
            diag_pixels=0; diag_sum=0; arrow_count=0; arrow_sum=0;
            points=0; timeout=0; title=0; prompt_seen=0;
            for(row=-6;row<=18;row++) begin menu[row]=0;prompts[row]=0;end
            while (!vs && timeout<1100000) begin tick();timeout++; end
            while (vs && timeout<1100000) begin tick();timeout++; end
            while (points<1024*864 && timeout<2400000) begin
                for (integer j=0;j<3;j++) begin
                    #1; pixel=1; if(j==0) clk=1;
                    #1; pixel=0; if(j==1) clk=0;
                    timeout++;
                    if (de) begin
`ifdef KA42_GPX
                        $fwrite(f,"%c%c%c",rgb[23:16],rgb[15:8],rgb[7:0]);
                        if (smoke && points>=2064 && points<2080 &&
                            rgb!==(((16'ha55a >> (points-2064)) & 1)!=0 ? 24'h2580e9 : 0))
                            $fatal(1,"GPX pixel %d = %h",points,rgb);
                        if (points==0) background=rgb;
                        else if (rgb!=background) begin
                            // The V1.3 banner and 4... result must survive the
                            // planar fetch, palette lookup and video pipeline.
                            if(points>=22*1024 && points<44*1024) title+=points-22*1024;
                            if(points>=66*1024 && points<88*1024 &&
                               points%1024>=528 && points%1024<576) begin
                                diag_pixels++;
                                diag_sum+=points-66*1024;
                            end
                            if(points%1024<36) begin
                                arrow_count++;
                                arrow_sum+=points%(22*1024);
                            end
                            if(smoke || boot_screen) prompt_seen=1;
                        end
                        // Exact illuminated-pixel count and weighted position
                        // of the three chevrons in a 36 by 22 character strip.
                        if(points%(22*1024)==22*1024-1) begin
                            if(arrow_count==33 && arrow_sum==372282) prompt_seen=1;
                            arrow_count=0; arrow_sum=0;
                        end
`else
                        bits={bits[6:0],!rgb[0]};
                        if(points%8==7) begin
                            $fwrite(f,"%c",bits);
                            col=(points/8)%128; y=points/1024;
                            if(y>=24 && y<48) title+=((y-24)*128+col+1)*(255-int'(bits));
                            for(row=-6;row<=18;row++) begin
                                integer yy;
                                yy=y-22*(row-9);
                                if(yy>=335 && yy<523) menu[row]+=((yy-335)*128+col+1)*(255-int'(bits));
                                if(yy>=574 && yy<594 && col<5) prompts[row]+=((yy-574)*5+col+1)*(255-int'(bits));
                            end
                        end
`endif
                        points++;
                    end
                end
            end
            $fclose(f);
`ifdef KA42_GPX
            if(points!=1024*864 || (smoke && !prompt_seen)) $fatal(1,"blank or incomplete GPX frame");
            if(boot_screen && (title!=2499904 || diag_pixels!=35 || diag_sum!=507420))
                $fatal(1,"GPX banner %d TEST 4 pixels %d checksum %d",title,diag_pixels,diag_sum);
            $display("GPX frame %s, LED %h, PC %h",filename,panel_leds,pc);
`else
            for(row=-6;row<=18;row++)
                if(menu[row]==1417470794 && prompts[row]==41824) prompt_seen=1;
            $display("screen title %d, points %d, prompt %b, LED %h, PC %h",title,points,prompt_seen,panel_leds,pc);
            if((boot_screen && title!=8149911) || points!=1024*864) $fatal(1,"screen title or resolution");
`endif
        end
    endtask
    task press(input [8:0] scan);
        begin
            key={~key[10],1'b1,scan}; repeat(400000) tick();
            key={~key[10],1'b0,scan}; repeat(400000) tick();
        end
    endtask
    bit seen;
    // A tiny ROM exercises the whole primary path without changing the
    // guest disk. Read MSER from ROM so a fetch cannot hide a data miss.
    integer cursor=0;
    task put_byte(input [7:0] v);
        begin firmware[cursor]=v; cursor=cursor+1; end
    endtask
    task put_long(input [31:0] v);
        for(integer j=0;j<4;j++) put_byte(v[8*j+:8]);
    endtask
    task store_long(input [31:0] address,value);
        begin
            put_byte('hd0); put_byte('h8f); put_long(value);
            put_byte('h9f); put_long(address);
        end
    endtask
    task read_sample(input [7:0] dest);
        begin
            put_byte('hd0); put_byte('h9f); put_long('h2000); put_byte(dest);
            put_byte('hdb); put_byte(39); put_byte(dest+1'b1);
        end
    endtask
`ifdef KA42_GPX
    task gpx_word(input [15:0] offset16,value);
        put_byte('hb0); put_byte('h8f); put_byte(value[7:0]); put_byte(value[15:8]);
        put_byte('h9f); put_long({16'h3c00,offset16});
    endtask
    // Run a short VAX program through the actual loader, CPU, option bus,
    // drawing engine, DDR and DAC before the long firmware regression.
    task gpx_rom;
        // Read the first, fifth and final bytes from the word-spaced socket.
        for(integer k=0;k<3;k++) begin
            put_byte('h9a); put_byte('h9f);
            put_long(k==2 ? 'h2017fffc : 'h20140000+16*k);
            put_byte(8'('h50+k));
        end
        gpx_word('h300,0);
        gpx_word('h302,0); gpx_word('h302,0); gpx_word('h302,0);
        gpx_word('h302,'h25); gpx_word('h302,'h80); gpx_word('h302,'he9);
        gpx_word('h0e,1); gpx_word('h14,'h160);
        gpx_word('h48,16); gpx_word('h4a,2);
        gpx_word('h4c,16); gpx_word('h52,1);
        gpx_word('h14,'h7c0); gpx_word('h0e,'ha55a);
        put_byte('hd0); put_byte(42); put_byte('h5b);
        put_byte('h11); put_byte('hfe);
    endtask
`endif
`ifdef KA42_SPX_DDR
    integer points_spx=0;
    bit measure=0;
    always @(negedge pixel) if (measure && de) begin
        if(rgb!==((points_spx>=1287 && points_spx<=1290) ? 24'h2580e9 : 24'd0))
            $fatal(1,"SPX pixel %d = %h",points_spx,rgb);
        points_spx++;
    end
    integer copy_beats=0;
    always @(posedge dut.machine_clk)
        if(dut.board.spx_display.spx.wide && dut.board.spx_display.spx.store &&
           dut.board.spx_display.spx.grant) copy_beats++;
    task store_fifo3(input [31:0] target,value);
        store_long('h39b000a0,target);
        store_long('h39b000a0,value);
    endtask
    task spx_rom;
        for(integer k=0;k<2;k++) begin
            put_byte('h3c); put_byte('h9f); // MOVZWL
            put_long(k==0 ? 'h20140000 : 'h2017fffc);
            put_byte(8'('h50+k));
        end
        store_long('h39b10000,0);
        store_long('h39b14000,0);
        for(integer k=0;k<3;k++) store_long('h39b1c000,0);
        store_long('h39b1c000,'h25);
        store_long('h39b1c000,'h80);
        store_long('h39b1c000,'he9);
        store_long('h38000507,'h01010101);
        put_byte('hd0); put_byte('h9f); put_long('h38000507); put_byte('h52);
        store_long('h39b20000,'hdeadbeef);
        put_byte('hd0); put_byte('h9f); put_long('h39b20000); put_byte('h53);
        // Read all three synchronous palette banks in sequence.
        store_long('h39b10000,1);
        for(integer k=0;k<3;k++) begin
            put_byte('hd0); put_byte('h9f); put_long('h39b1c000); put_byte(8'('h54+k));
        end
        store_long('h39302200,'h11223344);
        put_byte('h90); put_byte('h8f); put_byte('haa);
        put_byte('h9f); put_long('h39382302);
        put_byte('hd0); put_byte('h9f); put_long('h39302200); put_byte('h57);
        store_long('h3938613c,'h55555555);
        put_byte('hd0); put_byte('h9f); put_long('h3938a13c); put_byte('h58);
        store_long('h383ffffc,'h12345678);
        put_byte('hd0); put_byte('h9f); put_long('h383ffffc); put_byte('h59);
        // Upload to offscreen DDR and read the pixels through FIFO 1.
        store_long('h39b0000c,'h1f);
        store_long('h3900219c,'h55);
        store_long('h391001fc,'h2153);
        store_long('h39200004,'h40000000);
        put_byte('hd0); put_byte('h9f); put_long('h39b20014); put_byte('h5c);
        put_byte('hd1); put_byte('h5c); put_byte('h8f); put_long('h40000000);
        put_byte('h12); put_byte('hfe);
        store_long('h39b0000c,'h1f);
        store_long('h39b00040,'h789abcde);
        store_long('h397021d0,0); store_long('h397021d8,'h30000);
        store_long('h397021e0,'h3f200000); store_long('h397021fc,'h23a2);
        store_long('h39b00004,'h00800009); store_long('h39b00004,'h40000000);
        repeat(12) put_byte(1);
        store_long('h397021e4,'h3f200000); store_long('h397021fc,'h239c);
        store_long('h39b00004,'h050000a0); store_long('h39b00004,'h80000000);
        repeat(12) put_byte(1);
        put_byte('hd0); put_byte('h9f); put_long('h39b00060); put_byte('h5a);
        // TBC command in FIFO 3 followed by three packed glyph rows.
        store_long('h39b00004,'he90000);
        store_fifo3('h10021e0,'h3c200100);
        store_fifo3('h10023e8,4);
        store_fifo3('h10023d0,0); store_fifo3('h10023d8,'h30000);
        store_fifo3('h10023d4,0); store_fifo3('h10023dc,'h20000);
        store_fifo3('h11001fc,'h23a2);
        store_fifo3('h1200004,'h40000000);
        store_long('h39b000a0,'hffffffff);
        store_long('h39b000a0,'hff00ff00);
        store_long('h39b000a0,'h00ff00ff);
        store_fifo3('h12000b4,'h11223344);
        // Poll the free count until the trailing semaphore has retired.
        put_byte('hd1); put_byte('h8f); put_long(16384);
        put_byte('h9f); put_long('h39b000ac);
        put_byte('h12); put_byte('hf3);
        put_byte('hd0); put_byte('h9f); put_long('h38200108); put_byte('h5c);
        put_byte('hd0); put_byte('h9f); put_long('h39b000b4); put_byte('h5d);
        // The final reset must wait for both masked DDR writes.
        store_long('h3930e7b0,'h1234abcd);
        put_byte('hd1); put_byte('h8f); put_long('h1234abcd);
        put_byte('h9f); put_long('h3930e7b0); put_byte('h12); put_byte('hfe);
        store_long('h38200400,'h55555555); store_long('h38200404,'haaaaaaaa);
        store_fifo3('h10021ec,'h040a4248);
        store_fifo3('h10021f0,'h20202020);
        store_fifo3('h100e7b8,'h3d200400);
        store_fifo3('h10023d8,'h70000);
        store_fifo3('h10023dc,0);
        store_fifo3('h11001fc,'h239c);
        store_fifo3('h1200004,'h40000000);
        store_long('h39b000a0,'h81);
        store_fifo3('h120000c,15);
        repeat(12) put_byte(1);
        put_byte('hd1); put_byte(0); put_byte('h9f); put_long('h39b000a4);
        put_byte('h12); put_byte('hf7);
        // Two scrolling rows of 11 bytes with a scalar tail. Preserve
        // the byte immediately following each row.
        for(integer k=0;k<2;k++) begin
            store_long('h38200300+16*k,'h12345678+k);
            store_long('h38200304+16*k,'habcdef01+k);
            store_long('h38200308+16*k,'hf0eeddcc+k);
            store_long('h38200208+16*k,'h5a000000);
        end
        store_long('h393021d0,0); store_long('h393021d4,0);
        store_long('h393021d8,'ha0000); store_long('h393021dc,'h10000);
        store_long('h393021e0,'h200200); store_long('h393021e4,'h200300);
        store_long('h393021e8,'h100010); store_long('h393021ec,'h848b4248);
        store_long('h39302270,'h23b42003); store_long('h393021fc,'h23cb);
        put_byte('hd0); put_byte('h9f); put_long('h393021d0); put_byte('h5b);
        put_byte('hd0); put_byte(42); put_byte('h5b);
        put_byte('h11); put_byte('hfe);
    endtask
`endif
    task primary_rom;
        begin
            // Enable both sets and streams. The initial store must miss.
            put_byte('hd0); put_byte('h8f); put_long('hf0); put_byte('h50);
            put_byte('hda); put_byte('h50); put_byte(37);
            store_long('h2004,'haabbccdd);
            store_long('h2000,'h11223344);
            read_sample('h51);
            read_sample('h53);
            put_byte('h90); put_byte('h8f); put_byte('h55); // MOVB
            put_byte('h9f); put_long('h2001);
            read_sample('h55);
            put_byte('hda); put_byte('h50); put_byte(37); // rewrite flushes
            read_sample('h57);
            // A second CADR flush leaves the backup cache warm. Read the
            // other half of the line from the refilled primary cache.
            put_byte('hda); put_byte('h50); put_byte(37);
            read_sample('h59);
            put_byte('hd0); put_byte('h9f); put_long('h2004); put_byte('h5b);
            // Change the last byte of the warm line with a crossing
            // MOVL, then refill via the untouched longword first.
            store_long('h2007,'h12345678);
            put_byte('hd0); put_byte('h9f); put_long('h2000); put_byte('h50);
            put_byte('hd0); put_byte('h9f); put_long('h2004); put_byte('h5c);
            // Loop over three fetch beats, larger than the fetch window.
            for(integer k=0;k<5;k++) store_long('h1000+4*k,'h01010101);
            store_long('h1014,'he8110101); // NOP, NOP, BRB -24
            put_byte('h17); put_byte('h9f); put_long('h1000);
        end
    endtask
    integer i_hits=0,d_hits=0;
    always @(posedge clk) begin
        if (dut.instruction_lookup && dut.primary_hit) i_hits<=i_hits+1;
        if (dut.advance && dut.data_hit) d_hits<=d_hits+1;
    end
    initial begin : board_run
        scb_test=$test$plusargs("scb_test");
        if ($value$plusargs("hdd=%s",path)) begin
            sectors=ka42_open(path);
            if (sectors==0) $fatal(1,"expected writable raw disk image");
        end
`ifdef KA42_SPX_DDR
        fd=$fopen("../ka42a/VAXstationSPX.rom","rb");
`elsif KA42_GPX
        fd=$fopen("../ka42a/VAXstationGPX.rom","rb");
`else
        fd=$fopen("../ka42a/VAXstation.rom","rb");
`endif
        if (fd==0 || $fread(firmware,fd)!=ROM_LEN) $fatal(1,"firmware size");
        $fclose(fd);
`ifdef KA42_SPX_DDR
        if ($test$plusargs("spx_smoke")) spx_rom();
`elsif KA42_GPX
        if ($test$plusargs("gpx_smoke")) gpx_rom();
`endif
        if ($value$plusargs("ram_mb=%d",ram_mb)) begin
            // Distinct data at the end of each bank, at address zero and
            // in mono VRAM. Execute instructions from the highest bank.
            store_long('h20084000,'h10);
            store_long('h30000000,'h01020304);
            store_long(0,'h11223344);
            // Repeat INIT with the same bus address and different
            // station addresses. Only PAR_CTL selects the upper bank.
            store_long('h1000,'h00020000);
            store_long('h1004,'h01420000);
            store_long('h200e0004,1);
            store_long('h200e0000,'h1000);
            store_long('h200e0004,0);
            store_long('h200e0000,1);
            if (ram_mb>16) begin
                store_long('h1001000,'h00020000);
                store_long('h1001004,'h02420000);
                store_long('h200e0000,4); // STOP
                store_long('h20080014,2);
                put_byte('h90); put_byte(1); // MOVB #1,@#20080017
                put_byte('h9f); put_long('h20080017);
                put_byte('h9a); put_byte('h9f); put_long('h20080017); put_byte('h5c);
                put_byte('hd0); put_byte('h9f); put_long('h20080014); put_byte('h5d);
                store_long('h200e0000,1);
            end
            for (integer k=0;k<ram_mb/4;k++)
                store_long((k+1)*4194304-4,32'h55aa0000+k);
            for (integer k=0;k<ram_mb/4;k++) begin
                put_byte('hd0); put_byte('h9f); put_long((k+1)*4194304-4); put_byte(8'('h50+k));
            end
            put_byte('hd0); put_byte('h9f); put_long(0); put_byte('h58);
            put_byte('hd0); put_byte('h9f); put_long('h30000000); put_byte('h59);
            put_byte('hd0); put_byte('h9f); put_long('h20020000); put_byte('h5a);
            store_long(ram_mb*1048576-32,'h015b2ad0); // MOVL #42,R11 and NOP
            // JMP to the first unpopulated address. At 32 MiB this
            // would fetch from address zero if the bridge wrapped.
            store_long(ram_mb*1048576-28,'h00009f17);
            store_long(ram_mb*1048576-24,ram_mb*16);
            put_byte('h17); put_byte('h9f); put_long(ram_mb*1048576-32);
        end
        if ($test$plusargs("primary_test")) begin
            if ($test$plusargs("secondary_test")) store_long('h20084000,'h10);
            primary_rom();
        end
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
        for (n=0;n<ROM_LEN;n++) begin
            while(loader_wait) tick();
            loader_addr=n[26:0];
            loader_wr=1;tick();loader_wr=0;
        end
        while(loader_wait) tick();
        download=0;tick();
        if (!loaded) $fatal(1,"loader");
        if (panel_leds!==8'hff) $fatal(1,"panel reset");
`ifdef KA42_SPX_DDR
        if ($test$plusargs("spx_smoke")) begin
            while(dut.cpu.rf[11]!=42 && cycles<15000000) tick();
            for(integer k=0;k<2;k++) begin
                if(mem[4456448+'h200200/8+2*k]!=={32'habcdef01+k,32'h12345678+k} ||
                   mem[4456448+'h200208/8+2*k][31:0]!==32'h5aeeddcc+k)
                    $fatal(1,"SPX copy row %d",k);
            end
            if(mem[4456448+'h200400/8]!==64'haa8a8a8a55555575)
                $fatal(1,"SPX bitmap DDR %h",mem[4456448+'h200400/8]);
            if(copy_beats!=2) $fatal(1,"SPX expected two aligned writes, got %d",copy_beats);
            if(dut.cpu.rf[11]!=42 || dut.cpu.rf[0]!=={16'd0,firmware[393217],firmware[393216]} ||
               dut.cpu.rf[1]!=={16'd0,firmware[ROM_LEN-1],firmware[ROM_LEN-2]} ||
               dut.cpu.rf[2]!==32'h01010101 || dut.cpu.rf[3]!==32'hdeadbeef)
                $fatal(1,"SPX socket or DDR at PC %h: %h %h %h %h",pc,
                    dut.cpu.rf[0],dut.cpu.rf[1],dut.cpu.rf[2],dut.cpu.rf[3]);
            if(dut.cpu.rf[12]!==32'h00ff00ff || dut.cpu.rf[13]!==32'h11223344)
                $fatal(1,"SPX queued transfer %h semaphore %h",dut.cpu.rf[12],dut.cpu.rf[13]);
            if(dut.cpu.rf[10]!==32'h789abcde)
                $fatal(1,"SPX packed DDR transfer %h",dut.cpu.rf[10]);
            if(dut.cpu.rf[4]!==32'h25 || dut.cpu.rf[5]!==32'h80 || dut.cpu.rf[6]!==32'he9 ||
               dut.cpu.rf[7]!==32'h11aa3344 || dut.cpu.rf[8]!==32'haaaaaaaa || dut.cpu.rf[9]!==32'h12345678)
                $fatal(1,"SPX readback %h %h %h %h %h %h",dut.cpu.rf[4],dut.cpu.rf[5],
                      dut.cpu.rf[6],dut.cpu.rf[7],dut.cpu.rf[8],dut.cpu.rf[9]);
            while(frame_toggle && cycles<15500000) tick();
            while(!frame_toggle && cycles<16000000) tick();
            measure=1;
            while(frame_toggle && cycles<17000000) tick();
            if(points_spx!=1280*1024) $fatal(1,"SPX raster %d",points_spx);
            $display("PASS SPX ROM, FIFO, unaligned DDR, Bt459 and 1280x1024 raster");
            $finish;
            disable board_run;
        end
`elsif KA42_GPX
        if ($test$plusargs("gpx_smoke")) begin
            while(dut.cpu.rf[11]!=42 && cycles<10000000) tick();
            if(dut.cpu.rf[11]!=42 || dut.cpu.rf[0]!=1 || dut.cpu.rf[1]!='h55 ||
               dut.cpu.rf[2]!={24'b0,firmware[ROM_LEN-1]}) $fatal(1,"GPX option socket");
            grab_screen("gpx.ppm",0,seen);
            $display("PASS GPX option ROM and CPU-drawn colour pixels");
            $finish;
            disable board_run;
        end
`endif
        if ($test$plusargs("ram_mb=")) begin
            while (dut.cpu.rf[11]!=42 && cycles<15000000 && !fault) tick();
            if (fault || dut.cpu.rf[11]!=42 || dut.cpu.rf[8]!='h11223344 ||
                dut.cpu.rf[9]!='h01020304 || dut.cpu.rf[10][2:0]!=memory_code)
                $fatal(1,"RAM straps, aliases or instruction path at PC=%h",pc);
            for (integer k=0;k<ram_mb/4;k++)
                if (dut.cpu.rf[k]!==32'h55aa0000+k) $fatal(1,"bank %0d aliased",k);
            if (ram_mb>16 && (dut.cpu.rf[12]!==1 || dut.cpu.rf[13]!==32'h01000002))
                $fatal(1,"PAR_CTL byte and longword at %0d MiB",ram_mb);
            if (!saw_low_init || !dut.board.lance.status[0] ||
                dut.board.lance.station!==(ram_mb>16 ? 48'h024200000002 : 48'h014200000002))
                $fatal(1,"LANCE DMA bank at %0d MiB",ram_mb);
            expect_limit=1;
            for (integer wait_count=0;wait_count<400 && !fault;wait_count++) tick();
            if (!fault || !dut.bad_fetch || dut.fetch!=ram_mb*1048576)
                $fatal(1,"RAM boundary %d MiB fetch=%h",ram_mb,dut.fetch);
            $display("PASS MiSTer %0d MiB RAM, independent banks, VRAM, high fetch and limit",ram_mb);
            $finish;
        end
        if ($test$plusargs("primary_test")) begin
            while (steps<5000 && i_hits<8 && cycles<10000000) tick();
            if (dut.cadr!==8'hfc || i_hits<8 || d_hits!=4 ||
                dut.cpu.rf[1]!==32'h11223344 || dut.cpu.rf[3]!==32'h11223344 ||
                dut.cpu.rf[5]!==32'h11225544 || dut.cpu.rf[7]!==32'h11225544 ||
                dut.cpu.rf[2]!==128 || dut.cpu.rf[4]!==0 ||
                dut.cpu.rf[6]!==0 || dut.cpu.rf[8]!==128 ||
                dut.cpu.rf[9]!==32'h11225544 || dut.cpu.rf[10]!==128 ||
                dut.cpu.rf[11]!==32'haabbccdd || dut.cache_enabled!==$test$plusargs("secondary_test") ||
                dut.cpu.rf[0]!==32'h11225544 || dut.cpu.rf[12]!==32'h78bbccdd ||
                mem['h400]!==64'h78bbccdd11225544)
                $fatal(1,"primary PC %h I %d D %d refill %h:%h MSER %h %h %h %h",
                    pc,i_hits,d_hits,dut.cpu.rf[12],dut.cpu.rf[0],
                    dut.cpu.rf[2],dut.cpu.rf[4],dut.cpu.rf[6],dut.cpu.rf[8]);
            $display("PASS MiSTer CVAX primary I/D hits, MSER, byte and crossing writes and CADR flush");
            $finish;
        end
        if (SCREEN) begin
`ifdef KA42_GPX
            // GPX self-test duration depends on stalls and memory size.
            // Wait for the ROM to finish the countdown before sending keys.
            while(panel_leds!=8'h88 && cycles<64'd6000000000) tick();
            if(panel_leds!=8'h88) $fatal(1,"GPX power-up timeout PC %h",pc);
            repeat(80000000) tick();
`else
            repeat(91) begin
                repeat(10000000) tick();
                $display("screen step %d at %h LED %h",steps,pc,panel_leds);
                $fflush();
            end
`endif
            grab_screen(ROM_LEN==393216 ? "boot.pbm" : "boot.ppm",1,seen);
            // The diskless ROM asks for a boot device when the
            // keyboard and mouse both pass. Cancel with Ctrl-C.
            key={~key[10],1'b1,9'h14}; repeat(400000) tick();
            press(9'h21);
            key={~key[10],1'b0,9'h14}; repeat(16000000) tick();
            grab_screen(ROM_LEN==393216 ? "menu.pbm" : "menu.ppm",0,seen);
            press(9'h26); press(9'h5a);
            repeat(16000000) tick();
            grab_screen(ROM_LEN==393216 ? "console.pbm" : "console.ppm",0,seen);
            if(!seen) $fatal(1,"missing LK201 language selection or console prompt");
            $display("PASS KA42 workstation display and LK201");
            $finish;
            disable board_run;
        end
        if ($test$plusargs("dz_test")) begin
            check_dz();
            $finish;
        end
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
        if ($test$plusargs("mono_test") || scb_test) begin
            while (!mono_report && steps<240000000 && cycles<64'd750000000) tick();
            // V1.3 loads an initial sprite and 128 walking-bit patterns.
            if (!mono_report || !mono_irq || cursor_loads!=129*32)
                $fatal(1,"TEST F report %b IRQ %b cursor loads %0d PC %h",mono_report,mono_irq,cursor_loads,pc);
            $display("PASS KA42-A MONO TEST F, %0d cursor writes",cursor_loads);
            if (!scb_test && !$test$plusargs("interval_test")) begin
                $finish;
            end
        end
        if (scb_test) begin
            while (!(sent==5 && banner[23:0]==">>>") && steps<550000000 && cycles<64'd1900000000) tick();
            if (!mono_status || !saw_timer || !saw_scsi || !scb_dma || !scb_irq ||
                !scb_report || sent!=5 || banner[23:0]!==">>>")
                $fatal(1,"TEST F status %b TEST 8 %b TEST 6 DMA %b IRQ %b report %b",
                       mono_status,saw_timer,scb_dma,scb_irq,scb_report);
            $display("PASS DKB0 TEST 6");
            $finish;
        end
        if ($test$plusargs("interval_test")) begin
            while (!saw_timer && steps<450000000 && cycles<64'd1600000000) tick();
            if (!saw_timer) $fatal(1,"KA42 interval timer self-test failed");
            $display("PASS KA42-A interval timer TEST 8");
            $finish;
        end
        if (auto_test) begin
            while (banner!="em type: ffs" && steps<1100000000) tick();
            if (!saw_dz) $fatal(1,"KA42 DZ self-test failed");
            if (!saw_timer) $fatal(1,"KA42 interval timer self-test failed");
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
