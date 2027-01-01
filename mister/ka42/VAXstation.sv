module emu(
    `include "sys/emu_ports.vh"
);
    assign ADC_BUS='Z;
    assign USER_OUT='1;
    assign {UART_RTS,UART_DTR}=2'b11;
    assign {SD_SCK,SD_MOSI,SD_CS}='Z;
    assign {SDRAM_DQ,SDRAM_A,SDRAM_BA,SDRAM_CLK,SDRAM_CKE,SDRAM_DQML,
        SDRAM_DQMH,SDRAM_nWE,SDRAM_nCAS,SDRAM_nRAS,SDRAM_nCS}='Z;
    assign {VGA_SL,VGA_F1,VGA_SCALER,VGA_DISABLE,HDMI_FREEZE,HDMI_BLACKOUT,HDMI_BOB_DEINT}='0;
    assign {AUDIO_S,AUDIO_L,AUDIO_R,AUDIO_MIX,BUTTONS,LED_POWER,LED_DISK}='0;
    reg mono=0;
`ifdef KA42_SPX_DDR
    assign VIDEO_ARX=12'd5;
    assign VIDEO_ARY=12'd4;
`elsif KA42_GPX
    assign VIDEO_ARX=12'd32;
    assign VIDEO_ARY=12'd27;
`else
    reg [1:0] display_mode=0;
    assign VIDEO_ARX=display_mode[1] ? 12'd32 : 12'd4;
    assign VIDEO_ARY=display_mode[1] ? 12'd27 : 12'd3;
`endif
    wire clk,locked,video;
    pll pll(.refclk(CLK_50M),.rst(1'b0),.outclk_0(clk),.outclk_1(video),.locked(locked));
    assign CLK_VIDEO=video;
    assign CE_PIXEL=1;
    assign DDRAM_CLK=clk;
`ifndef KA42_SPX_DDR
`ifndef KA42_GPX
    assign DDRAM_BURSTCNT=1;
`endif
`endif
    wire [127:0] status;
    wire [10:0] ps2;
    wire [24:0] mouse;
    wire [1:0] buttons;
    wire readonly,buff_wr;
    wire [3:0] mount,rd,wr,ack;
    wire [64:0] rtc;
    wire [63:0] size;
    wire [31:0] lba[4];
    wire [5:0] count[4];
    wire [7:0] din[4];
    wire [7:0] dout,loader_data;
    wire [13:0] addr;
    // A replacement ROM requires a fresh core load. Do not let
    // another file transfer overwrite firmware in a running guest.
    wire raw_download,loaded;
    wire download=raw_download && !loaded;
    wire loader_wr,loader_wait,fault;
    wire [26:0] loader_addr;
    wire [31:0] pc;
    assign count[0]=0;
    assign count[1]=0;
    wire [2:0] disk_count;
    assign count[2]={3'b0,disk_count};
    assign count[3]=0;
    assign lba[1]=0;
    wire target,disk_rd,disk_wr;
    wire disk_ack=target ? ack[2] : ack[0];
    assign lba[2]=lba[0];
    assign din[2]=din[0];
    assign rd[0]=!target && disk_rd;
    assign wr[0]=!target && disk_wr;
    assign rd[2]=target && disk_rd;
    assign wr[2]=target && disk_wr;
    localparam CONF_STR={
        "VAXstation;;",
        "D4S0,IMGDSK,Mount DKA0;",
        "D3S1,NVR,Mount watch NVRAM;",
        "D6S2,IMGDSK,Mount DKA100;",
        "D5S3,IMGDSK,Mount DKB0;",
        "O[10],DKB0 writes,Disabled,Enabled;",
        "O[6:5],Watch year,Calendar,DEC 1982,Since 1970,Guest;",
        "O[7],Boot at first prompt,Off,On;",
        "D3F1,ROM,Load KA42-A firmware;",
        "O[1],DKA0 writes,Disabled,Enabled;",
        "O[8],DKA100 writes,Disabled,Enabled;",
        "O[2],LANCE Ethernet,Disconnected,TAP;",
        "O[15:13],Memory,16 MiB,4 MiB,8 MiB,12 MiB,20 MiB,24 MiB,32 MiB;",
`ifdef KA42_SPX_DDR
        "-,SPX Colour;",
`elsif KA42_GPX
        "-,GPX Colour;",
`else
        "O[12:11],Console,Serial Console,Monochrome,GPX Colour,SPX Colour;",
        "h0-,Unavailable - using serial;",
`endif
        "h1-,Apply on next reset;",
        "h2-,Video underrun;",
`ifndef KA42_SPX_DDR
`ifndef KA42_GPX
        "O[9],Diagnostic LEDs,On,Off;",
`endif
`endif
        "R[0],Reset;"
    };
    // Console straps are sampled at reset. Never reset a running guest
    // when the operator browses the options. Colour cards are absent.
    // Four MiB onboard plus a 4, 8, 12 or 16 MiB module. An 8 or 16 MiB
    // module accepts a further 4 or 12 MiB module. Code zero in the
    // MiSTer settings preserves the original 16 MiB guest configuration.
    wire [2:0] select_memory=status[15:13]==1 ? 0 : status[15:13]==2 ? 1 :
                             status[15:13]==3 ? 2 : status[15:13]==4 ? 4 :
                             status[15:13]==5 ? 5 : status[15:13]==6 ? 7 : 3;
    reg [2:0] memory_code=3;
    always @(posedge clk) if(reset || download || !loaded) memory_code<=select_memory;
`ifdef KA42_SPX_DDR
    wire select_mono=1;
`elsif KA42_GPX
    wire select_mono=1;
`else
    wire select_mono=status[12:11]==1;
`endif
    wire underrun;
    reg [1:0] error_sync;
    always @(posedge clk) error_sync<={error_sync[0],underrun};
    hps_io #(.CONF_STR(CONF_STR),.VDNUM(4),.WIDE(0),.BLKSZ(2)) hps_io(
        .clk_sys(clk),.HPS_BUS(HPS_BUS),.buttons(buttons),.status(status),.ps2_key(ps2),.ps2_mouse(mouse),
        .ioctl_wait(download && loader_wait),.ioctl_download(raw_download),.ioctl_wr(loader_wr),
        .ioctl_addr(loader_addr),.ioctl_dout(loader_data),.status_menumask({9'b0,loaded && status[8],
            loaded && status[10],loaded && status[1],loaded,error_sync[1],select_mono!=mono || memory_code!=select_memory,status[12]}),
        .RTC(rtc),.img_mounted(mount),.img_size(size),.img_readonly(readonly),
        .sd_lba(lba),.sd_blk_cnt(count),.sd_rd(rd),.sd_wr(wr),.sd_ack(ack),
        .sd_buff_wr(buff_wr),.sd_buff_dout(dout),.sd_buff_din(din),.sd_buff_addr(addr));
    reg [3:0] startup=15;
    always @(posedge clk or negedge locked)
        if(!locked) startup<=15;
        else startup<={startup[2:0],RESET || status[0] || buttons[1]};
    wire reset=|startup;
    always @(posedge clk) if(reset || download || !loaded) mono<=select_mono;
    reg [31:0] sectors=0;
    reg ro=1;
    always @(posedge clk) if(mount[0]) begin
        sectors<=|size[63:41] || |size[8:0] ? 0 : size[40:9];
        ro<=readonly;
    end
    reg [31:0] second_size=0;
    reg second_ro=1;
    always @(posedge clk) if(mount[2]) begin
        second_size<=|size[63:41] || |size[8:0] ? 0 : size[40:9];
        second_ro<=readonly;
    end
    reg [31:0] b_size=0;
    reg b_ro=1;
    always @(posedge clk) if(mount[3]) begin
        b_size<=|size[63:41] || |size[8:0] ? 0 : size[40:9];
        b_ro<=readonly;
    end
    wire rx_valid,key_valid,take,tx_valid;
    wire [7:0] rx_data,key_data,tx_data;
    wire lk_valid,keyboard_command,serial_take;
    wire [7:0] lk_data;
    ka42_keys lk(.clk(clk),.reset(reset || !mono || !loaded),.osd(OSD_STATUS),.key(ps2),
        .command_valid(keyboard_command),.command(tx_data),.valid(lk_valid),.data(lk_data),.take(take && mono));
    keyboard keys(.clk(clk),.reset(reset || mono),.osd(OSD_STATUS),.key(ps2),
        .valid(key_valid),.data(key_data),.take(take && !rx_valid));
    // Keep the UART at 115200 on the 20 MHz system clock.
    localparam integer UART_TICKS=174;
    ka42_uart_rx #(.BIT_CLOCKS(UART_TICKS)) receiver(.clk(clk),.reset(reset),
        .rx(UART_RXD),.valid(rx_valid),.data(rx_data),.take(mono ? serial_take : take && rx_valid));
    reg [9:0] shift;
    reg [3:0] left;
    reg [7:0] timer;
    wire tx_busy=left!=0;
    assign UART_TXD=tx_busy ? shift[0] : 1'b1;
    always @(posedge clk) begin
        if (reset) left<=0;
        else if (tx_valid) begin
            shift<={1'b1,tx_data,1'b0}; timer<=UART_TICKS-1; left<=10;
        end else if (tx_busy) begin
            if (timer==0) begin
                shift<={1'b1,shift[9:1]}; timer<=UART_TICKS-1; left<=left-1'b1;
            end else timer<=timer-1'b1;
        end
    end
    // Finish the fault decode in the CPU clock domain before crossing
    // to the faster raster clock. Only the indicator is delayed.
    (* preserve *) reg fault_indicator;
    always @(posedge clk) fault_indicator<=!reset && fault;
    wire nv_loading,nv_load,nv_changed,nv_saving;
    wire [7:0] nv_index,nv_byte,nv_slot,nv_value;
    ka42_nvram battery(.clk(clk),.mount(mount[1]),.readonly(readonly),.size(size),
        .startup(!loaded),.rd(rd[1]),.wr(wr[1]),.ack(ack[1]),.buff_wr(buff_wr),
        .addr(addr[8:0]),.dout(dout),.din(din[1]),.loading(nv_loading),.restore(nv_load),
        .index(nv_index),.data(nv_byte),.changed(nv_changed),.slot(nv_slot),
        .value(nv_value),.saving(nv_saving));
    assign LED_USER=fault_indicator || |rd || |wr || nv_saving;
    wire [7:0] panel_leds;
    // Build-only console strap for diskless power-up diagnostics.
`ifdef KA42_LOCAL_CONSOLE
    localparam bit LOCAL_CONSOLE=1;
`else
    localparam bit LOCAL_CONSOLE=0;
`endif
    wire [7:0] origin,be;
    wire [15:0] command,cx,cy;
    wire [511:0] sprite;
    wire cpu_busy,cpu_valid,cpu_rd,cpu_wr,frame_toggle;
    wire [28:0] cpu_addr;
    wire [23:0] text_rgb,mono_rgb;
    wire text_h,text_v,text_de,mono_h,mono_v,mono_de;
    wire [63:0] cpu_out;
`ifdef KA42_SPX_DDR
    wire s_rd,s_wr,s_busy,s_valid;
    wire [18:0] s_addr;
    wire [63:0] s_dout;
    wire [7:0] s_index,s_be;
    wire [23:0] s_colour;
    wire [10:0] sx,sy;
`elsif KA42_GPX
    wire g_rd,g_wr,g_busy,g_valid;
    wire [17:0] g_addr;
    wire [63:0] g_dout;
    wire [8:0] g_index;
    wire [23:0] g_colour;
    wire [10:0] g_origin;
    wire [15:0] g_command,g_cx,g_cy;
    wire [511:0] g_sprite;
`endif
    ka42_machine #(.LOCAL_CONSOLE(LOCAL_CONSOLE)) machine(
`ifdef KA42_SPX_DDR
        .s_pixel(video),.s_busy(s_busy),.s_valid(s_valid),.s_din(DDRAM_DOUT),
        .s_index(s_index),.spx_rgb(s_colour),.spx_x(sx),.spx_y(sy),
        .s_addr(s_addr),.s_dout(s_dout),.s_be(s_be),.s_rd(s_rd),.s_wr(s_wr),
`elsif KA42_GPX
        .g_pixel(video),.g_busy(g_busy),.g_valid(g_valid),.g_din(DDRAM_DOUT),
        .g_index(g_index),.g_colour(g_colour),.g_rd(g_rd),.g_wr(g_wr),
        .g_addr(g_addr),.g_dout(g_dout),.g_origin(g_origin),.g_command(g_command),
        .g_cx(g_cx),.g_cy(g_cy),.g_sprite(g_sprite),
`endif
        .memory_code(memory_code),.panel_leds(panel_leds),.net_enabled(status[2]),.autoboot(status[7]),.clk(clk),.reset(reset || nv_loading),
        .rtc(rtc),.watch_mode(status[6:5]),.nv_load(nv_load),.nv_index(nv_index),
        .nv_byte(nv_byte),.nv_changed(nv_changed),.nv_slot(nv_slot),.nv_value(nv_value),
        .download(download),.loader_wr(loader_wr),
        .loader_addr(loader_addr),.loader_data(loader_data),.loader_wait(loader_wait),.loaded(loaded),
        .media_changed({mount[3],mount[2],mount[0]}),
        .sectors(sectors),.protected_disk(ro || !status[1]),
        .secondary_sectors(second_size),.secondary_protect(second_ro || !status[8]),.target(target),
        .b_sectors(b_size),.b_protect(b_ro || !status[10]),.b_ack(ack[3]),
        .b_lba(lba[3]),.b_rd(rd[3]),.b_wr(wr[3]),.b_din(din[3]),
        .lba(lba[0]),.rd(disk_rd),.wr(disk_wr),.ack(disk_ack),.buff_wr(buff_wr),.addr(addr[11:0]),.block_count(disk_count),
        .dout(dout),.din(din[0]),.rx_valid(mono ? lk_valid : rx_valid || key_valid),
        .rx_data(mono ? lk_data : rx_valid ? rx_data : key_data),.monochrome(mono),
        .serial_valid(rx_valid),.serial_data(rx_data),.serial_take(serial_take),
        .keyboard_command(keyboard_command),.mouse(mouse),.video_origin(origin),.frame_toggle(frame_toggle),
        .cursor_command(command),.cursor_x(cx),.cursor_y(cy),.sprite(sprite),
        .take(take),.tx_valid(tx_valid),.tx_data(tx_data),.tx_busy(tx_busy),.fault(fault),.pc(pc),
        .busy(cpu_busy),.valid(cpu_valid),.ddr_data(DDRAM_DOUT),.ddr_rd(cpu_rd),
        .ddr_we(cpu_wr),.ddr_addr(cpu_addr),.ddr_out(cpu_out),.be(be));
`ifdef KA42_SPX_DDR
    ka42_spx_video screen(.clk(clk),.pixel(video),.reset(reset),.enable(loaded && !download),
        .origin(origin),.sx(sx),.sy(sy),.colour(s_colour),.s_index(s_index),
        .cpu_rd(cpu_rd),.cpu_wr(cpu_wr),.cpu_addr(cpu_addr),.cpu_be(be),.cpu_out(cpu_out),
        .cpu_busy(cpu_busy),.cpu_valid(cpu_valid),.busy(DDRAM_BUSY),.data(DDRAM_DOUT),
        .s_busy(s_busy),.s_valid(s_valid),.s_be(s_be),
        .s_rd(s_rd),.s_wr(s_wr),.s_addr(s_addr),.s_dout(s_dout),
        .valid(DDRAM_DOUT_READY),.rd(DDRAM_RD),.wr(DDRAM_WE),.dout(DDRAM_DIN),
        .burstcount(DDRAM_BURSTCNT),.addr(DDRAM_ADDR),.be(DDRAM_BE),
        .hs(VGA_HS),.vs(VGA_VS),.de(VGA_DE),.rgb({VGA_R,VGA_G,VGA_B}),
        .frame_toggle(frame_toggle),.underrun(underrun));
`elsif KA42_GPX
    ka42_gpx_video screen(.clk(clk),.pixel(video),.reset(reset),.enable(loaded && !download),
        .origin(g_origin),.command(g_command),.cx(g_cx),.cy(g_cy),.sprite(g_sprite),
        .cpu_rd(cpu_rd),.cpu_wr(cpu_wr),.cpu_addr(cpu_addr),.cpu_be(be),.cpu_out(cpu_out),
        .cpu_busy(cpu_busy),.cpu_valid(cpu_valid),.busy(DDRAM_BUSY),.data(DDRAM_DOUT),
        .g_busy(g_busy),.g_valid(g_valid),.g_index(g_index),.g_colour(g_colour),
        .g_rd(g_rd),.g_wr(g_wr),.g_addr(g_addr),.g_dout(g_dout),
        .valid(DDRAM_DOUT_READY),.rd(DDRAM_RD),.wr(DDRAM_WE),.dout(DDRAM_DIN),
        .burstcount(DDRAM_BURSTCNT),.addr(DDRAM_ADDR),.be(DDRAM_BE),
        .hs(VGA_HS),.vs(VGA_VS),.de(VGA_DE),.rgb({VGA_R,VGA_G,VGA_B}),
        .frame_toggle(frame_toggle),.underrun(underrun));
`else
    assign DDRAM_DIN=cpu_out;
    ka42_mono screen(.clk(clk),.pixel(video),.reset(reset),.enable(mono && loaded && !download),
        .origin(origin),.command(command),.cx(cx),.cy(cy),.sprite(sprite),
        .cpu_rd(cpu_rd),.cpu_wr(cpu_wr),.cpu_addr(cpu_addr),.cpu_be(be),
        .cpu_busy(cpu_busy),.cpu_valid(cpu_valid),.busy(DDRAM_BUSY),
        .valid(DDRAM_DOUT_READY),.data(DDRAM_DOUT),.rd(DDRAM_RD),.wr(DDRAM_WE),
        .addr(DDRAM_ADDR),.be(DDRAM_BE),.hs(mono_h),.vs(mono_v),.de(mono_de),
        .rgb(mono_rgb),.frame_toggle(frame_toggle),.underrun(underrun));
    reg [2:0] vr;
    reg [10:0] sync,state;
    always @(posedge video) begin
        display_mode<={display_mode[0],mono};
        vr<={vr[1:0],RESET || !locked};
        sync<={status[9],panel_leds,loaded,fault_indicator};
        state<=sync;
    end
    ka42_terminal terminal(.clk(video),.reset(|vr),.tx(UART_TXD),.loaded(state[1]),.fault(state[0]),
        .hide_leds(state[10]),.leds(state[9:2]),
        .rgb(text_rgb),.hs(text_h),.vs(text_v),.de(text_de));
    assign {VGA_R,VGA_G,VGA_B,VGA_HS,VGA_VS,VGA_DE}=display_mode[1] ?
        {mono_rgb,mono_h,mono_v,mono_de} : {text_rgb,text_h,text_v,text_de};
`endif
endmodule
