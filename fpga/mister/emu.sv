// MiSTer diagnostic bring-up wrapper. This is not a bootable VAX system.
module emu (
    `include "sys/emu_ports.vh"
);
    wire clk_sys,pll_locked;
    pll pll(.refclk(CLK_50M),.rst(RESET),.outclk_0(clk_sys),.locked(pll_locked));
    wire [127:0] status;
    wire [1:0] buttons;
    wire downloading, ioctl_wr;
    wire test_busy,boot_busy,console_active,boot_failed,boot_reset,boot_write;
    wire [15:0] boot_address;
    wire [7:0] boot_data;
    wire [10:0] ps2_key;
    wire stopped, parity_error, b_clock, m_clock;
    reg [11:0] settle_count=0;
    wire [15:0] ioctl_index;
    wire [26:0] ioctl_addr;
    wire [7:0] ioctl_dout;
    // R actions pulse the selected status bit and close the OSD, so results
    // are immediately visible: https://mister-devel.github.io/MkDocs_MiSTer/developer/conf_str/
    localparam CONF_STR={"VAX750;;F1,RDM,Load register writes;",
        "O[3:2],Boot device,A,B,C,D;",
        "O[5:4],Power-on action,Halt,Boot,Restart-Boot,Restart-Halt;",
        "O[8:6],Key switch,Local,Secure,Remote,Remote-Secure,Off;",
        "R[11],Start VAX ROM console;R[10],Run CPU smoke tests;R[9],Panel Reset;R[0],Core Reset (service);V,v0.4;"};
    hps_io #(.CONF_STR(CONF_STR)) hps_io (
        .clk_sys(clk_sys), .HPS_BUS(HPS_BUS), .status(status), .buttons(buttons),.ps2_key(ps2_key),
        .ioctl_download(downloading), .ioctl_wr(ioctl_wr),
        .ioctl_index(ioctl_index), .ioctl_addr(ioctl_addr), .ioctl_dout(ioctl_dout),
        .ioctl_wait((|settle_count) | test_busy | boot_busy), .ioctl_din(8'hff), .ioctl_upload_req(1'b0),
        .status_menumask(16'b0), .status_set(1'b0), .info_req(1'b0)
    );
    reg [9:0] powerup=0;
    always @(posedge clk_sys or negedge pll_locked)
        if(!pll_locked) powerup<=0;
        else if (!(&powerup)) powerup<=powerup+1'b1;
    wire [1:0] panel_boot, panel_start, panel_lrd;
    wire panel_lock, panel_power, panel_init_l, panel_remote;
    vax750_panel_controls panel_controls(
        .boot_position(status[3:2]), .action_position(status[5:4]),
        .key_position(status[8:6]), .reset_button(status[9]),
        .power_good(pll_locked), .fp_boot_h(panel_boot), .fp_start_h(panel_start),
        .lrd_h(panel_lrd), .fp_lock_h(panel_lock), .power_on(panel_power),
        .pb_init_l(panel_init_l), .remote_enabled(panel_remote));
    // Register OSD/key decoding before it reaches the CPU's half-cycle RAM
    // paths. Board reset/PLL loss still assert asynchronously; panel/service
    // selection changes take one host clock, far shorter than a button press.
    wire asynchronous_reset=RESET | !pll_locked;
    wire reset_request=!panel_power | !panel_init_l | status[0] | buttons[1] | !(&powerup);
    reg reset=1;
    always @(posedge clk_sys or posedge asynchronous_reset)
        if(asynchronous_reset) reset<=1;
        else reset<=reset_request;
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
    wire test_passed,test_failed,test_reset,test_write;
    wire [15:0] test_address;
    wire [7:0] test_data,test_expected,test_received,test_mask;
    wire [6:0] test_checks;
    wire [8:0] test_pc;
    wire [15:0] machine_address=boot_busy ? boot_address : test_busy ? test_address : address;
    mister_console_boot bootstrap(.clk(clk_sys),.reset(reset),.start(status[11]),
        .cancel(downloading | status[10]),.read_data(read_data),.busy(boot_busy),
        .active(console_active),.failed(boot_failed),.cpu_reset(boot_reset),
        .write(boot_write),.address(boot_address),.write_data(boot_data));
    mister_diagnostic_runner tests(.clk(clk_sys),.reset(reset),.start(status[10]),
        .cpu_stopped(stopped),.parity_error(parity_error),
        .download(downloading | status[11]),.read_data(read_data),.busy(test_busy),.passed(test_passed),
        .failed(test_failed),.cpu_reset(test_reset),.write(test_write),.address(test_address),
        .write_data(test_data),.expected(test_expected),.received(test_received),.mask(test_mask),
        .checks(test_checks),.pc(test_pc));
    reg previous_download=0,file_loaded=0;
    reg [26:0] file_bytes=0;
    always @(posedge clk_sys) begin
        previous_download<=downloading;
        if(reset) begin file_loaded<=0;file_bytes<=0;end
        else begin
            if(downloading && !previous_download) begin
                file_bytes<=(ioctl_wr && ioctl_index==1 && !(|settle_count) && !test_busy) ? 1 : 0;
                file_loaded<=0;
            end else if(downloading && ioctl_wr && ioctl_index==1 && !(|settle_count) && !test_busy)
                file_bytes<=file_bytes+1'b1;
            if(!downloading && previous_download) file_loaded<=file_bytes!=0;
        end
    end
    wire [31:0] wh,display_wh;
    mister_status_capture #(.WIDTH(32)) wh_capture(.clk(clk_sys),.asynchronous_data(wh),.stable_data(display_wh));
    wire [13:0] cs;
    wire [31:0] wbus, mbus, cmi;
    wire [7:0] console_rx_data,console_tx_data;
    wire console_rx_valid,console_tx_ready,console_rx_toggle,console_tx_toggle,console_halt_l;
    reg [4:0] usec_divider=0;
    always @(posedge clk_sys) usec_divider<=usec_divider==24 ? 0 : usec_divider+1'b1;
    ka750_system #(.PANEL_INPUTS(1),.CONSOLE(1)) machine(
        .console_rx_data(console_rx_data),.console_rx_valid(console_rx_valid),
        .console_tx_ready(console_tx_ready),.console_rx_toggle(console_rx_toggle),
        .console_tx_toggle(console_tx_toggle),.console_tx_data(console_tx_data),
        .console_halt_l(console_halt_l),.usec_clk_h(usec_divider<12),
        .panel_boot_h(panel_boot), .panel_start_h(panel_start), .panel_lock_h(panel_lock),
        .reference_osc(oscillator_divider[3]), .host_clk(clk_sys),
        .reset(reset | test_reset | boot_reset), .write(boot_busy ? boot_write : test_busy ? test_write : write),
        .address(machine_address), .write_data(boot_busy ? boot_data : test_busy ? test_data : write_data),
        .host_read_data(read_data), .debug_cs(cs), .debug_wbus(wbus),
        .debug_mbus(mbus), .debug_cmi(cmi), .debug_wh(wh), .debug_stopped(stopped),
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
    wire visible=x<640 && y<480;
    assign CLK_VIDEO=clk_sys;
    assign CE_PIXEL=ce;
    wire [23:0] panel_rgb;
    vax750_panel_video panel_video(.clk(clk_sys),.x(x),.y(y+10'd128),
        .boot_position(status[3:2]),.action_position(status[5:4]),.key_position(status[8:6]),
        .power_on(panel_power),.parity_error(display_status[11]),
        .reset_pressed(!panel_init_l),.remote_enabled(panel_remote),
        .run_known(console_active && !boot_busy && !boot_failed),.run_lamp(console_halt_l),.rgb(panel_rgb));
    wire [23:0] console_rgb;
    mister_console_video console(.clk(clk_sys),.x(x),.y(y),.status(display_status),.wh(display_wh),
        .host_address(machine_address),.fail_address(test_address),.busy(test_busy),
        .passed(test_passed),.failed(test_failed),.power_on(panel_power),.loading(downloading),
        .file_loaded(file_loaded),.file_bytes(file_bytes),.checks(test_checks),
        .expected(test_expected),.received(test_received),.mask(test_mask),.rgb(console_rgb));
    wire [23:0] terminal_rgb;
    mister_terminal terminal(.clk(clk_sys),.reset(reset | boot_reset | test_reset),
        .active(console_active),.starting(boot_busy),.failed(boot_failed),.ps2_key(ps2_key),
        .tx_data(console_tx_data),.tx_toggle(console_tx_toggle),.rx_toggle(console_rx_toggle),
        .tx_ready(console_tx_ready),.rx_valid(console_rx_valid),.rx_data(console_rx_data),
        .input_overrun(),.x(x),.y(y),.rgb(terminal_rgb));
    reg [1:0] hs_pipe,vs_pipe,de_pipe,panel_pipe;
    always @(posedge clk_sys) begin
        hs_pipe<={hs_pipe[0],!(x>=656 && x<752)};
        vs_pipe<={vs_pipe[0],!(y>=490 && y<492)};
        de_pipe<={de_pipe[0],visible};
        panel_pipe<={panel_pipe[0],y<128};
    end
    assign VGA_HS=hs_pipe[1], VGA_VS=vs_pipe[1], VGA_DE=de_pipe[1];
    assign {VGA_R,VGA_G,VGA_B}=panel_pipe[1] ? panel_rgb : console_active ? terminal_rgb : console_rgb;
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
