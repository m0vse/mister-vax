module emu #(parameter VIDEO_BIT_CLOCKS=522) (
    `include "sys/emu_ports.vh"
);
    // Enable the arithmetic subset only with a matching control store.
`ifdef KA750_FP_ARITH
    localparam FP_ARITH=1'b1;
`else
    localparam FP_ARITH=1'b0;
`endif
    // Optional DEUNA and Linux DDR mailbox.
`ifdef KA750_DEUNA
    localparam DEUNA=1'b1;
`else
    localparam DEUNA=1'b0;
`endif
    assign ADC_BUS='Z;
    assign USER_OUT='1;
    assign {UART_RTS,UART_DTR}=2'b11;
    assign {SD_SCK,SD_MOSI,SD_CS}='Z;
    assign {SDRAM_DQ,SDRAM_A,SDRAM_BA,SDRAM_CLK,SDRAM_CKE,SDRAM_DQML,
        SDRAM_DQMH,SDRAM_nWE,SDRAM_nCAS,SDRAM_nRAS,SDRAM_nCS}='Z;
    assign {VGA_SL,VGA_F1,VGA_SCALER,VGA_DISABLE,HDMI_FREEZE,HDMI_BLACKOUT,HDMI_BOB_DEINT}='0;
    assign {AUDIO_S,AUDIO_L,AUDIO_R,AUDIO_MIX,BUTTONS,LED_POWER}='0;
    assign VIDEO_ARX=4;
    assign VIDEO_ARY=3;

    wire clk,locked,video;
    pll pll(.refclk(CLK_50M),.rst(1'b0),.outclk_0(clk),.outclk_1(video),.locked(locked));
    reg [3:0] startup=4'hf;
    always @(posedge clk or negedge locked)
        if(!locked) startup<=4'hf;
        else startup<={startup[2:0],RESET};
    wire reset=|startup;
    wire [127:0] status;
    wire [10:0] ps2_key;
    wire key_valid,key_take;
    wire [7:0] key_data;
    wire [1:0] buttons;
    wire [4:0] mount,rd,wr,ack;
    wire readonly,buff_wr;
    wire [63:0] size;
    wire [31:0] lba[5];
    wire [5:0] count[5];
    wire [7:0] din[5];
    wire [7:0] dout;
    wire [13:0] addr;
    localparam CONF_STR={
        "VAX750;;",
        "S0,TAPTU5,Mount TU58;",
        "S1,DSKIMG,Mount DUA0;",
        "S2,DSKIMG,Mount DUA1;",
        "S3,DSKIMG,Mount DBA0;",
        "S4,ISO,DUA1 CD override (read only);",
        "O[2:1],Boot device,A,B,C,D;",
        "O[9:7],Key,Local,Secure,Off,Remote,Remote Secure;",
        "O[5:4],Power-on action,Halt,Boot,Restart then Halt,Restart then Boot;",
        "P1,Machine settings;",
        "P1O[6],Console columns,80,132;",
        "P1O[15:13],CPU speed,Max,1x,2x,3x,4x;",
`ifdef KA750_FP_ARITH
        "P1O[16],FP750 on reset,Installed,Absent;",
`endif
        "P1O[12:10],RAM on reset,2 MB,1 MB,4 MB,6 MB,8 MB,10 MB,12 MB,14 MB;",
        "R[0],CPU reset;"
    };
    wire [64:0] rtc;
    wire toy_seed;
    wire [31:0] toy_base;
    rtc_seed clock_seed(.clk(clk),.rtc(rtc),.valid(toy_seed),.base(toy_base));
    hps_io #(.CONF_STR(CONF_STR),.VDNUM(5),.WIDE(0),.BLKSZ(2)) hps_io(
        .clk_sys(clk),.RTC(rtc),.HPS_BUS(HPS_BUS),.buttons(buttons),.status(status),.ps2_key(ps2_key),
        .ioctl_wait(1'b0),.status_menumask(16'b0),
        .img_mounted(mount),.img_size(size),.img_readonly(readonly),
        .sd_lba(lba),.sd_blk_cnt(count),.sd_rd(rd),.sd_wr(wr),.sd_ack(ack),
        .sd_buff_wr(buff_wr),.sd_buff_dout(dout),.sd_buff_din(din),.sd_buff_addr(addr));
    assign wr[0]=0;
    assign din[0]=0;
    wire [7:0] disk_byte;
    wire [31:0] disk_lba;
    assign din[1]=disk_byte;
    assign din[2]=disk_byte;
    assign count[1]=0;
    assign count[2]=0;
    assign count[3]=0;
    assign lba[1]=disk_lba;
    assign lba[2]=disk_lba;
    assign lba[4]=disk_lba;
    assign wr[4]=0;
    assign din[4]=0;
    assign count[4]=0;
    wire [1:0] disk_rd,disk_send,disk_ack,disk_mount;
    wire [63:0] disk_size;
    wire disk_readonly;
    ka750_media media(.clk(clk),.reset(reset),.mount(mount),.ack(ack),.size(size),
        .readonly(readonly),.disk_rd(disk_rd),.disk_send(disk_send),.disk_ack(disk_ack),
        .disk_mount(disk_mount),.disk_size(disk_size),.disk_readonly(disk_readonly),
        .iso_rd(rd[4]),.rd(rd[2:1]),.send(wr[2:1]));

    localparam [7:0] BASE=8'h30;
    wire [4:0] tape_id;
    wire [31:0] guest_lba;
    wire guest_rd,guest_ack;
    tape_label label_reader(.clk(clk),.mount(mount[0]),.size(size),.ack(ack[0]),
        .wr(buff_wr),.addr(addr),.data(dout),.lba(lba[0]),.rd(rd[0]),
        .guest_lba(guest_lba),.guest_rd(guest_rd),.guest_ack(guest_ack),.id(tape_id));
    wire micro_commit,active,tx,mounted,dispatching,parity_error,present,unsupported;
    // EK-KA750-TD-002 §2.1.1.3. Both secure positions inhibit INIT.
    wire [2:0] key=status[9:7];
    wire secure=key==1 || key==4;
    // EK-KA750-TD-002 2.1.1.1, CMCC E111/E123/E128. Initialise
    // memory once per FPGA configuration. INIT retains the array.
    // Cover every selectable bank even if Main is still sending options.
    reg [21:0] init_word=0;
    wire initializing=init_word!=22'h380000;
    wire filling=initializing && !reset;
    wire cpu_reset=key==2 || (!secure && (status[0] || buttons[1]));
    // Do not move the NXM boundary while software is running.
    reg [4:0] ram_mb=2;
    reg fp_absent=0;
    always @(posedge clk) if(reset || cpu_reset) begin
        fp_absent<=status[16];
        case(status[12:10])
            0: ram_mb<=2;
            1: ram_mb<=1;
            default: ram_mb<={1'b0,status[12:10],1'b0};
        endcase
    end
    // Keep DDR, UART, TU58, interval timer and TODR on the 20 MHz
    // clock. Only the CPU and FP750 use the fractional cycle enable.
    // Zero preserves full speed for existing MiSTer configurations.
    // Interpolate the measured VMS VUPS curve for 0.65 VUP per step.
    reg [8:0] rate;
    always @* case(status[15:13])
        1: rate=33;
        2: rate=65;
        3: rate=108;
        4: rate=160;
        default: rate=256;
    endcase
    reg [8:0] pace;
    always @(posedge clk)
        if(reset || cpu_reset) pace<=0;
        else pace<={1'b0,pace[7:0]}+rate;
    assign LED_USER=active;
    assign LED_DISK={1'b1,|ack};
    wire [31:0] pc;
    wire [7:0] ir;
    wire [13:0] micro_address;
    fault_report diagnostics(.clk(clk),.reset(reset || cpu_reset),.guest_tx(tx),
        .present(present),.parity_error(parity_error),.unsupported(unsupported),
        .pc(pc),.ir(ir),.address(micro_address),.serial_tx(UART_TXD));
    keyboard local_input(.clk(clk),.reset(reset || cpu_reset),.osd(OSD_STATUS),
        .key(ps2_key),.valid(key_valid),.data(key_data),.take(key_take));
    wire link_up,in_valid,in_last,in_ready,out_valid,out_last,out_ready,net_enabled;
    wire [7:0] in_data,out_data;
    wire [63:0] io_sample;
    wire cpu_busy,cpu_valid,cpu_rd,cpu_wr;
    wire [28:0] cpu_addr;
    wire [7:0] cpu_be;
    wire [63:0] cpu_data;
    wire [28:0] core_mem_addr;
    wire [63:0] core_mem_data;
    wire [7:0] core_mem_be;
    wire core_mem_wr,core_mem_rd;
    // A2 selects the second DDR page. Encoded zero has zero stored
    // check bits. Leave the DEUNA mailbox outside both 14 MiB ranges.
    always @(posedge clk)
        if(filling && !cpu_busy) init_word<=init_word+1'b1;
    assign cpu_addr=initializing ? {BASE[7:1],init_word[0],init_word[21:1]} : core_mem_addr;
    assign cpu_data=initializing ? 64'd0 : core_mem_data;
    assign cpu_be=initializing ? 8'hff : core_mem_be;
    assign cpu_rd=!initializing && core_mem_rd;
    assign cpu_wr=initializing ? filling : core_mem_wr;
    generate if(DEUNA) begin : network
        wire net_req,net_wr,net_done;
        wire [9:0] net_index;
        wire [63:0] net_data;
        deuna_mailbox mailbox_port(.clk(clk),.reset(reset),.enabled(net_enabled),
            .micro_commit(micro_commit),.dispatching(dispatching),
            .io_sample(io_sample),.cpu_sample({8'h75,cpu_reset,!present || parity_error || unsupported,micro_address,ir,pc}),
            .read_data(DDRAM_DOUT),.link_up(link_up),.in_valid(in_valid),.in_last(in_last),
            .in_ready(in_ready),.in_data(in_data),.out_ready(out_ready),.out_valid(out_valid),
            .out_last(out_last),.out_data(out_data),.net_req(net_req),.net_wr(net_wr),
            .net_index(net_index),.net_data(net_data),.net_done(net_done));
        deuna_ddr mux(.clk(clk),.reset(reset),.cpu_rd(cpu_rd),.cpu_wr(cpu_wr),
            .cpu_addr(cpu_addr),.cpu_be(cpu_be),.cpu_data(cpu_data),.cpu_busy(cpu_busy),
            .cpu_valid(cpu_valid),.net_req(net_req),.net_wr(net_wr),.net_index(net_index),
            .net_data(net_data),.net_done(net_done),.busy(DDRAM_BUSY),.valid(DDRAM_DOUT_READY),
            .rd(DDRAM_RD),.wr(DDRAM_WE),.addr(DDRAM_ADDR),.data(DDRAM_DIN),.be(DDRAM_BE));
    end else begin : direct_ram
        assign {link_up,in_valid,in_last,in_data,out_ready}=12'd0;
        assign {cpu_busy,cpu_valid}={DDRAM_BUSY,DDRAM_DOUT_READY};
        assign {DDRAM_RD,DDRAM_WE,DDRAM_ADDR,DDRAM_DIN,DDRAM_BE}={cpu_rd,cpu_wr,cpu_addr,cpu_data,cpu_be};
    end endgenerate
    ka750_system #(.WITH_ECC(1),.IMAGE("store.hex"),.BOOT_IMAGE("dd.hex"),.BIT_CLOCKS(174),.TAPE_FRAME_CLOCKS(5208),
                   .CLOCKS_PER_US(20),.WITH_FP_ARITH(FP_ARITH),.WITH_DEUNA(DEUNA)) machine(
        .toy_seed(toy_seed), .toy_base(toy_base),
        .peer_lock_request(1'b0), .peer_unlock(1'b0), .peer_lock_granted(),
        .link_up(link_up),.in_valid(in_valid),.in_last(in_last),.in_ready(in_ready),.in_data(in_data),
        .out_ready(out_ready),.out_valid(out_valid),.out_data(out_data),.out_last(out_last),.net_enabled(net_enabled),
        .io_sample(io_sample),.clk(clk),.reset(reset),.cpu_reset(cpu_reset || initializing),.fp_absent(fp_absent),.cpu_advance(pace[8]),
        .aclo(1'b0),.panel_halt(1'b0),.panel_action(~status[5:4]),
        .boot_device(~status[2:1]),.panel_locked(secure),.rx(UART_RXD),.tx(tx),
        .key_valid(key_valid),.key_data(key_data),.key_take(key_take),
        .installed_bytes({ram_mb,20'b0}),.base_page(BASE),.memscr(32'b0),
        .mba_mount(mount[3]),.mba_ack(ack[3]),.mba_rd(rd[3]),.mba_send(wr[3]),
        .mba_byte(din[3]),.mba_sector(lba[3]),
        .disk_mount(disk_mount),.disk_readonly(disk_readonly),.disk_size(disk_size),
        .disk_rd(disk_rd),.disk_send(disk_send),.disk_out(disk_byte),.disk_sector(disk_lba),
        .disk_ack(disk_ack),.disk_wr(buff_wr),.disk_addr(addr),.disk_data(dout),
        .img_mounted(mount[0]),.img_size(size),.sd_ack(guest_ack),.sd_buff_wr(buff_wr),
        .sd_buff_addr(addr),.sd_buff_dout(dout),.sd_lba(guest_lba),.sd_blk_cnt(count[0]),
        .sd_rd(guest_rd),.tape_active(active),.tape_mounted(mounted),
        .pc(pc),.ir(ir),.address(micro_address),
        .micro_commit(micro_commit),.dispatching(dispatching),.unsupported(unsupported),.parity_error(parity_error),.present(present),
        .DDRAM_CLK(DDRAM_CLK),.DDRAM_BUSY(cpu_busy),.DDRAM_BURSTCNT(DDRAM_BURSTCNT),
        .DDRAM_ADDR(core_mem_addr),.DDRAM_DOUT(DDRAM_DOUT),.DDRAM_DOUT_READY(cpu_valid),
        .DDRAM_RD(core_mem_rd),.DDRAM_DIN(core_mem_data),.DDRAM_BE(core_mem_be),.DDRAM_WE(core_mem_wr));
    assign CLK_VIDEO=video;
    assign CE_PIXEL=1;
    reg [2:0] video_reset=7;
    reg [17:0] source,meta,indicators;
    always @(posedge clk)
        source<={tape_id,mounted,active,dispatching,cpu_reset,!present || parity_error || unsupported,status[9:4],status[2:1]};
    always @(posedge video or negedge locked)
        if(!locked) video_reset<=7;
        else video_reset<={video_reset[1:0],RESET};
    always @(posedge video) begin
        meta<=source;
        indicators<=meta;
    end
    paper_console #(.BIT_CLOCKS(VIDEO_BIT_CLOCKS)) terminal(
        .clk(video),.reset(|video_reset),.tx(tx),.wide(indicators[4]),
        .tape_id(indicators[17:13]),.mounted(indicators[12]),.active(indicators[11]),.running(indicators[10]),
        .cpu_reset(indicators[9]),.fault(indicators[8]),.device(indicators[1:0]),
        .action(indicators[3:2]),.key(indicators[7:5]),
        .rgb({VGA_R,VGA_G,VGA_B}),.hs(VGA_HS),.vs(VGA_VS),.de(VGA_DE));
endmodule
