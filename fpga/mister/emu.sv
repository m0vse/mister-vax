// MiSTer diagnostic bring-up wrapper. This is not a bootable VAX system.
module emu (
    `include "sys/emu_ports.vh"
);
    wire clk_sys,pll_locked;
    pll pll(.refclk(CLK_50M),.rst(RESET),.outclk_0(clk_sys),.locked(pll_locked));
    wire [127:0] status;
    wire [1:0] buttons;
    wire downloading, ioctl_wr;
    wire [15:0] ioctl_index;
    wire [26:0] ioctl_addr;
    wire [7:0] ioctl_dout;
    localparam CONF_STR={"VAX750;;F1,RDM,Load register writes;T[0],Reset;V,v0.1;"};
    hps_io #(.CONF_STR(CONF_STR)) hps_io (
        .clk_sys(clk_sys), .HPS_BUS(HPS_BUS), .status(status), .buttons(buttons),
        .ioctl_download(downloading), .ioctl_wr(ioctl_wr),
        .ioctl_index(ioctl_index), .ioctl_addr(ioctl_addr), .ioctl_dout(ioctl_dout),
        .ioctl_wait(|settle_count), .ioctl_din(8'hff), .ioctl_upload_req(1'b0),
        .status_menumask(16'b0), .status_set(1'b0), .info_req(1'b0)
    );
    reg [9:0] powerup=0;
    always @(posedge clk_sys or negedge pll_locked)
        if(!pll_locked) powerup<=0;
        else if (!(&powerup)) powerup<=powerup+1'b1;
    wire reset=RESET | !pll_locked | status[0] | buttons[1] | !(&powerup);
    // Slow oscillator for initial physical bring-up, not original CPU speed.
    reg [3:0] oscillator_divider=0;
    always @(posedge clk_sys) oscillator_divider<=oscillator_divider+1'b1;
    // RDM file: repeating address-low, address-high, data bytes. No CPU reset
    // during download: writes include DCS loading and explicit clock controls.
    reg [1:0] lane=0;
    reg [15:0] address=0;
    reg [7:0] write_data=0;
    reg write=0;
    // FETCH/STEP controls must settle through the slower CPU clock before
    // the next host write. Backpressure keeps that true for fast downloads.
    reg [11:0] settle_count=0;
    always @(posedge clk_sys) begin
        write<=0;
        if(reset) settle_count<=0;
        else if(|settle_count) settle_count<=settle_count-1'b1;
        if(reset || !downloading) lane<=0;
        else if(ioctl_wr && ioctl_index==1 && !(|settle_count)) begin
            case(lane)
                0: begin address[7:0]<=ioctl_dout; lane<=1; end
                1: begin address[15:8]<=ioctl_dout; lane<=2; end
                2: begin
                    write_data<=ioctl_dout; write<=1; lane<=0;
                    settle_count<=12'hfff;
                end
            endcase
        end
    end
    wire [7:0] read_data;
    wire [13:0] cs;
    wire [31:0] wbus, mbus, cmi;
    wire stopped, parity_error, b_clock, m_clock;
    ka750_system machine(
        .reference_osc(oscillator_divider[3]), .host_clk(clk_sys),
        .reset(reset), .write(write), .address(address), .write_data(write_data),
        .host_read_data(read_data), .debug_cs(cs), .debug_wbus(wbus),
        .debug_mbus(mbus), .debug_cmi(cmi), .debug_stopped(stopped),
        .debug_parity(parity_error), .debug_b_clock(b_clock), .debug_m_clock(m_clock)
    );
    wire [121:0] display_status;
    mister_status_capture display_capture(.clk(clk_sys),
        .asynchronous_data({cs,wbus,mbus,cmi,parity_error,stopped,b_clock,m_clock,read_data}),
        .stable_data(display_status));
    // 640x480 status display at 25MHz pixel enable. Rows show the live CS,
    // WBUS, MBUS, CMI and host register readback, MSB on the left.
    wire ce=1'b1;
    reg [9:0] x=0,y=0;
    always @(posedge clk_sys) begin
        if(ce) begin
            if(x==799) begin
                x<=0;
                if(y==524) y<=0; else y<=y+1'b1;
            end else x<=x+1'b1;
        end
    end
    reg [31:0] row;
    always @* case(y[8:6])
        0: row={18'b0,display_status[121:108]};
        1: row=display_status[107:76];
        2: row=display_status[75:44];
        3: row=display_status[43:12];
        4: row={20'b0,display_status[11:0]};
        default: row=0;
    endcase
    wire visible=x<640 && y<480;
    wire bit_on=x<512 && row[31-x[8:4]];
    assign CLK_VIDEO=clk_sys;
    assign CE_PIXEL=ce;
    assign VGA_HS=!(x>=656 && x<752);
    assign VGA_VS=!(y>=490 && y<492);
    assign VGA_DE=visible;
    assign VGA_R=visible ? (display_status[11] ? 8'h80 : 8'h00) : 8'h00;
    assign VGA_G=visible && bit_on ? 8'hc0 : 8'h00;
    assign VGA_B=visible && !bit_on ? 8'h20 : 8'h00;
    assign VIDEO_ARX=13'd4, VIDEO_ARY=13'd3;
    assign VGA_SL=0, VGA_F1=0, VGA_SCALER=0, VGA_DISABLE=0;
    assign HDMI_FREEZE=0, HDMI_BLACKOUT=0, HDMI_BOB_DEINT=0;
    assign AUDIO_L=0, AUDIO_R=0, AUDIO_S=0, AUDIO_MIX=0;
    assign LED_USER=parity_error;
    assign LED_DISK=0, LED_POWER={1'b1,!stopped}, BUTTONS=0;
    assign ADC_BUS='z;
    assign USER_OUT='1;
    assign UART_TXD=1, UART_RTS=0, UART_DTR=0;
    assign {SD_SCK,SD_MOSI,SD_CS}='z;
    assign {SDRAM_DQ,SDRAM_A,SDRAM_BA,SDRAM_CLK,SDRAM_CKE,SDRAM_DQML,
            SDRAM_DQMH,SDRAM_nWE,SDRAM_nCAS,SDRAM_nRAS,SDRAM_nCS}='z;
    assign {DDRAM_CLK,DDRAM_BURSTCNT,DDRAM_ADDR,DDRAM_DIN,
            DDRAM_BE,DDRAM_RD,DDRAM_WE}='0;
endmodule
