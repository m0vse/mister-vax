module emu (
    `include "sys/emu_ports.vh"
);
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

    wire clk,locked;
    pll pll(.refclk(CLK_50M),.rst(1'b0),.outclk_0(clk),.locked(locked));
    reg [3:0] startup=4'hf;
    always @(posedge clk or negedge locked)
        if(!locked) startup<=4'hf;
        else startup<={startup[2:0],RESET};
    wire reset=|startup;
    wire [127:0] status;
    wire [1:0] buttons;
    wire [2:0] mount,rd,wr,ack;
    wire readonly,buff_wr;
    wire [63:0] size;
    wire [31:0] lba[3];
    wire [5:0] count[3];
    wire [7:0] din[3];
    wire [7:0] dout;
    wire [13:0] addr;
    localparam CONF_STR={
        "VAX750;;",
        "S0,TAPTU5,Mount TU58;",
        "S1,DSKIMG,Mount DUA0;",
        "S2,DSKIMG,Mount DUA1;",
        "O[2:1],Boot device,A,B,C,D;",
        "O[3],Key,Local,Secure;",
        "R[0],CPU reset;"
    };
    hps_io #(.CONF_STR(CONF_STR),.VDNUM(3),.WIDE(0),.BLKSZ(2)) hps_io(
        .clk_sys(clk),.HPS_BUS(HPS_BUS),.buttons(buttons),.status(status),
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
    assign lba[1]=disk_lba;
    assign lba[2]=disk_lba;

    localparam [7:0] BASE=8'h30;
    wire ready,copy_write,ram_read,ram_write;
    wire [20:0] offset;
    wire [28:0] ram_addr;
    wire [63:0] copy_data,ram_data;
    wire [7:0] ram_be;
    boot_copy loader(.clk(clk),.reset(reset),.busy(DDRAM_BUSY),
        .done(ready),.write(copy_write),.offset(offset),.data(copy_data));
    assign DDRAM_ADDR=ready ? ram_addr : {BASE,offset};
    assign DDRAM_DIN=ready ? ram_data : copy_data;
    assign DDRAM_BE=ready ? ram_be : 8'hff;
    assign DDRAM_RD=ready && ram_read;
    assign DDRAM_WE=ready ? ram_write : copy_write;
    wire active,tx;
    assign LED_USER=active;
    assign LED_DISK={1'b1,|ack};
    assign UART_TXD=tx;
    ka750_system #(.IMAGE("store.hex"),.BIT_CLOCKS(174),.TAPE_FRAME_CLOCKS(5208),
                   .CLOCKS_PER_US(20)) machine(
        .clk(clk),.reset(reset || !ready),.cpu_reset(status[0] || buttons[1]),
        .aclo(1'b0),.panel_halt(1'b0),.panel_action(2'b11),
        .boot_device(~status[2:1]),.panel_locked(status[3]),.rx(UART_RXD),.tx(tx),
        .installed_bytes(25'h200000),.base_page(BASE),.memscr(32'b0),
        .disk_mount(mount[2:1]),.disk_readonly(readonly),.disk_size(size),
        .disk_rd(rd[2:1]),.disk_send(wr[2:1]),.disk_out(disk_byte),.disk_sector(disk_lba),
        .disk_ack(ack[2:1]),.disk_wr(buff_wr),.disk_addr(addr),.disk_data(dout),
        .img_mounted(mount[0]),.img_size(size),.sd_ack(ack[0]),.sd_buff_wr(buff_wr),
        .sd_buff_addr(addr),.sd_buff_dout(dout),.sd_lba(lba[0]),.sd_blk_cnt(count[0]),
        .sd_rd(rd[0]),.tape_active(active),
        .DDRAM_CLK(DDRAM_CLK),.DDRAM_BUSY(DDRAM_BUSY),.DDRAM_BURSTCNT(DDRAM_BURSTCNT),
        .DDRAM_ADDR(ram_addr),.DDRAM_DOUT(DDRAM_DOUT),.DDRAM_DOUT_READY(DDRAM_DOUT_READY),
        .DDRAM_RD(ram_read),.DDRAM_DIN(ram_data),.DDRAM_BE(ram_be),.DDRAM_WE(ram_write));
    assign CLK_VIDEO=clk;
    assign CE_PIXEL=1;
    paper_console terminal(.clk(clk),.reset(reset),.tx(tx),
        .rgb({VGA_R,VGA_G,VGA_B}),.hs(VGA_HS),.vs(VGA_VS),.de(VGA_DE));
endmodule
