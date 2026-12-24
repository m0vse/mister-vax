// MiSTer diagnostic bring-up wrapper. This is not a bootable VAX system.
module emu #(parameter FP750_CONTROL=0,RDM_TAPE_CHARACTER_CYCLES=13021,RDM_TAPE_TURNAROUND_CYCLES=52084,PCS_INSTALLED=1) (
    `include "sys/emu_ports.vh"
);
    wire clk_sys,clk_video,pll_locked;
    pll pll(.refclk(CLK_50M),.rst(RESET),.outclk_0(clk_sys),.outclk_1(clk_video),.locked(pll_locked));
    wire [127:0] status;
    wire [1:0] buttons;
    wire downloading, ioctl_wr,tape_download_wait;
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
    wire [2:0] img_mounted,sd_rd,sd_ack;
    wire img_readonly,disk_unit,disk_rd,target_write;
    wire [31:0] disk_lba;
    wire sd_buff_wr;
    wire [63:0] img_size;
    wire [13:0] sd_buff_addr;
    wire [7:0] sd_buff_dout;
    wire [31:0] sd_lba[3];
    wire [5:0] sd_blk_cnt[3];
    wire [7:0] sd_buff_din[3];
    assign sd_rd[1]=disk_rd && !disk_unit;
    assign sd_rd[2]=disk_rd && disk_unit;
    assign sd_lba[1]=disk_lba;
    assign sd_lba[2]=disk_lba;
    assign sd_blk_cnt[2]=0;
    assign sd_blk_cnt[1]=0;
    assign sd_buff_din[1]=sd_buff_din[2];
    assign sd_blk_cnt[0]=0;
    assign sd_buff_din[0]=0;
    localparam CONF_STR={"VAX750;;",
        "S0,TAPBIN,TU58 cartridge;S1,DSKIMG,MASSBUS 0;S2,DSKIMG,MASSBUS 1;",
        "O[19],Drive 0,Protect,Permit;O[20],Drive 1,Protect,Permit;",
        "O[3:2],Boot device,A,B,C,D;",
        "O[18],Bootstrap ROMs,Later,Early;",
        "O[5:4],Power-on action,Halt,Boot,Restart-Boot,Restart-Halt;",
        "O[8:6],Key switch,Local,Secure,Remote,Remote-Secure,Off;",
        "O[14:12],RAM,2 MB,128 KB,256 KB,512 KB,1 MB,4 MB,8 MB,14 MB;",
        "O[17],Console columns,80,132;",
        "R[9],Panel Reset;P1,Service;P1F1,RDM,Load register writes;",
        "P1R[10],Run CPU smoke tests;P1R[0],Core Reset (service);V,v0.8;"};
    hps_io #(.CONF_STR(CONF_STR),.VDNUM(3)) hps_io (
        .clk_sys(clk_sys), .HPS_BUS(HPS_BUS), .status(status), .buttons(buttons),.ps2_key(ps2_key),
        .img_mounted(img_mounted),.img_readonly(img_readonly),.img_size(img_size),.sd_lba(sd_lba),.sd_blk_cnt(sd_blk_cnt),
        .sd_rd(sd_rd),.sd_wr({target_write && disk_unit,target_write && !disk_unit,1'b0}),.sd_ack(sd_ack),.sd_buff_addr(sd_buff_addr),
        .sd_buff_wr(sd_buff_wr),.sd_buff_dout(sd_buff_dout),.sd_buff_din(sd_buff_din),
        .ioctl_download(downloading), .ioctl_wr(ioctl_wr),
        .ioctl_index(ioctl_index), .ioctl_addr(ioctl_addr), .ioctl_dout(ioctl_dout),
        .ioctl_wait((|settle_count) | test_busy | boot_busy | tape_download_wait), .ioctl_din(8'hff), .ioctl_upload_req(1'b0),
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
    wire [23:0] ram_bytes;
    vax750_ram_size ram_size(.selection(status[14:12]),.bytes(ram_bytes));
    reg [2:0] previous_ram_selection=0;
    always @(posedge clk_sys) previous_ram_selection<=status[14:12];
    wire ram_reconfigure=previous_ram_selection!=status[14:12];
    wire reset_request=!panel_power | !panel_init_l | status[0] | buttons[1] | ram_reconfigure | !(&powerup);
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
    // S0 is the normal F12 and MGL path. Older SSH launchers send F2.
    wire mount_busy,mount_valid,media_changed,mount_bad;
    wire [17:0] mount_address;
    wire [7:0] mount_data;
    mister_tu58_mount slot(.clk(clk_sys),.reset(asynchronous_reset),
        .mounted(img_mounted[0]),.size(img_size),.lba(sd_lba[0]),.rd(sd_rd[0]),
        .ack(sd_ack[0]),.buffer_address(sd_buff_addr),.buffer_data(sd_buff_dout),
        .buffer_write(sd_buff_wr),.blocked(tape_download_wait),
        .busy(mount_busy),.valid(mount_valid),.address(mount_address),
        .data(mount_data),.changed(media_changed),.bad(mount_bad));
    // Unit zero accepts short boot images. Only full removable or
    // fixed-drive images may be selected as a writable target.
    reg [19:0] disk_blocks=0,target_blocks=0;
    reg target_locked=1,disk_locked=1;
    wire [19:0] blocks=img_size[28:9];
    wire aligned=img_size[63:29]==0 && img_size[8:0]==0;
    wire full_pack=blocks==131680 || blocks==171798 || blocks==242606 ||
                   blocks==340670 || blocks==500384 || blocks==1008000;
    always @(posedge clk_sys) begin
        if(asynchronous_reset) begin disk_blocks<=0;target_blocks<=0;target_locked<=1;disk_locked<=1;end
        else begin
            if(img_mounted[1]) begin
                disk_blocks<=aligned && (blocks<=340670 || full_pack) ? blocks : 0;
                disk_locked<=img_readonly || !aligned || !full_pack;
            end
            if(img_mounted[2]) begin
                target_blocks<=aligned && full_pack ? blocks : 0;
                target_locked<=img_readonly || !aligned || !full_pack;
            end
        end
    end
    wire cartridge_downloading=mount_busy || (downloading && ioctl_index[5:0]==2);
    wire tape_wr=mount_busy ? mount_valid : ioctl_wr;
    wire [26:0] tape_addr=mount_busy ? {9'b0,mount_address} : ioctl_addr;
    wire [7:0] tape_byte=mount_busy ? mount_data : ioctl_dout;
    reg rdm_active=0;
    reg cartridge_previous=0,cartridge_present=0,cartridge_bad=0,cartridge_mount_pending=0;
    reg [18:0] cartridge_count=0;
    reg [4:0] cartridge_label=0;
    reg [31:0] cartridge_crc=32'hffffffff;
    function [31:0] crc_byte(input [31:0] crc,input [7:0] value);
        reg [31:0] c;integer bit_index;
        begin
            c=crc^value;
            for(bit_index=0;bit_index<8;bit_index=bit_index+1)c=c[0]?(c>>1)^32'hedb88320:c>>1;
            crc_byte=c;
        end
    endfunction
    always @(posedge clk_sys)begin
        cartridge_previous<=cartridge_downloading;
        if(media_changed || asynchronous_reset)begin cartridge_bad<=0; cartridge_present<=0;cartridge_mount_pending<=0;end
        if(cartridge_downloading && !cartridge_previous)begin
            cartridge_present<=0;cartridge_bad<=0;cartridge_mount_pending<=0;
            cartridge_count<=tape_wr?1:0;
            cartridge_crc<=tape_wr?crc_byte(32'hffffffff,tape_byte):32'hffffffff;
            if(tape_wr && (tape_addr!=0 || tape_download_wait))cartridge_bad<=1;
        end else if(cartridge_downloading && tape_wr)begin
            if(tape_addr!=cartridge_count || cartridge_count>=262144 || tape_download_wait)cartridge_bad<=1;
            if(cartridge_count<262145)cartridge_count<=cartridge_count+1'b1;
            cartridge_crc<=crc_byte(cartridge_crc,tape_byte);
        end
        if(!cartridge_downloading && cartridge_previous && !media_changed && !mount_bad)begin
            cartridge_mount_pending<=!cartridge_bad && cartridge_count==262144;
            case(~cartridge_crc)
                // CRC selects the printed label; SHA-256 pins package provenance.
                `include "rdm/cartridge_crc.vh"
                default:cartridge_label<=0;
            endcase
        end
        if(cartridge_mount_pending && !tape_download_wait && !cartridge_downloading && !media_changed && !asynchronous_reset)begin
            cartridge_present<=1;cartridge_mount_pending<=0;
        end
    end
    // Media removal affects only the TU58 transport. The KC750 keeps
    // running ECKAA from its own RAM, including while no cartridge is in.
    wire rdm_reset=reset || !rdm_active;
    wire [15:0] rdm_address,rdm_pc,rdm_tape_reads;
    wire [7:0] rdm_write_data,rdm_tx_data;
    wire rdm_write,rdm_rx_toggle,rdm_tx_toggle,rdm_fault,rdm_tape_error,rdm_tape_motion;
    wire [7:0] read_data;
    wire test_passed,test_failed,test_reset,test_write;
    wire [15:0] test_address;
    wire [7:0] test_data,test_expected,test_received,test_mask;
    wire [6:0] test_checks;
    wire [8:0] test_pc;
    wire [15:0] machine_address=rdm_active ? rdm_address : boot_busy ? boot_address : test_busy ? test_address : address;
    wire ram_initialized,ram_request,ram_write,ram_ready;
    wire [21:0] ram_word_address;
    wire [31:0] ram_write_data,ram_read_data;
    wire [6:0] ram_read_checks;
    wire ram_disable_ecc;
    wire [3:0] ram_byte_enable;
    wire [1:0] ram_response_status;
    // Enter the ROM once DDR initialization is complete. Media changes
    // never reset a running VAX. Service operations explicitly take over.
    wire service_request=status[10] || (downloading && ioctl_index==1);
    reg console_start_pending=1;
    wire console_start=console_start_pending && ram_initialized && !reset &&
                       !service_request && !cartridge_downloading && !media_changed;
    always @(posedge clk_sys) begin
        if(reset) console_start_pending<=1;
        else if(console_start || service_request) console_start_pending<=0;
    end
    // A capacity change is a guest power cycle. Hold CPU reset throughout
    // clearing, rather than giving slow B-clock state a one-host-clock pulse.
    reg ram_configuring=0;
    always @(posedge clk_sys or posedge asynchronous_reset)
        if(asynchronous_reset) ram_configuring<=0;
        else if(ram_reconfigure) ram_configuring<=1;
        else if(ram_initialized) ram_configuring<=0;

    wire [28:0] cmi_ddr_address,tape_ddr_address;
    wire [63:0] cmi_ddr_din,tape_ddr_din;
    wire [7:0] cmi_ddr_be,tape_ddr_be;
    wire cmi_ddr_rd,cmi_ddr_we,cmi_ddr_busy,cmi_ddr_ready;
    wire tape_ddr_rd,tape_ddr_we,tape_ddr_busy,tape_ddr_ready;
    wire media_request,media_ready;
    wire [17:0] media_address;
    wire [7:0] media_data;
    mister_tu58_ddram cartridge_storage(
        .clk(clk_sys),.power_reset(asynchronous_reset),
        .invalidate(cartridge_downloading || media_changed),
        .download_write(cartridge_downloading && tape_wr && tape_addr<262144),
        .download_address(tape_addr[17:0]),.download_data(tape_byte),.download_wait(tape_download_wait),
        .media_request(media_request),.media_address(media_address),.media_ready(media_ready),.media_data(media_data),
        .busy(tape_ddr_busy),.dout(DDRAM_DOUT),.dout_ready(tape_ddr_ready),
        .address(tape_ddr_address),.din(tape_ddr_din),.be(tape_ddr_be),.rd(tape_ddr_rd),.we(tape_ddr_we));
    mister_ddram_mux shared_ddr(
        .clk(clk_sys),.reset(asynchronous_reset),
        .a_address(cmi_ddr_address),.a_din(cmi_ddr_din),.a_be(cmi_ddr_be),
        .a_rd(cmi_ddr_rd),.a_we(cmi_ddr_we),.a_busy(cmi_ddr_busy),.a_ready(cmi_ddr_ready),
        .b_address(tape_ddr_address),.b_din(tape_ddr_din),.b_be(tape_ddr_be),
        .b_rd(tape_ddr_rd),.b_we(tape_ddr_we),.b_busy(tape_ddr_busy),.b_ready(tape_ddr_ready),
        .busy(DDRAM_BUSY),.dout_ready(DDRAM_DOUT_READY),
        .address(DDRAM_ADDR),.din(DDRAM_DIN),.be(DDRAM_BE),.rd(DDRAM_RD),.we(DDRAM_WE));
    vax750_cmi_ddram main_ram(.clk(clk_sys),.power_reset(asynchronous_reset),
        .abort_request(reset | test_reset | boot_reset),.reconfigure(ram_reconfigure),
        .ram_bytes(ram_bytes),.initialized(ram_initialized),.request(ram_request),
        .write_enable(ram_write),.disable_ecc(ram_disable_ecc),.word_address(ram_word_address),.write_data(ram_write_data),
        .byte_enable(ram_byte_enable),.ready(ram_ready),.read_data(ram_read_data),.read_checks(ram_read_checks),
        .response_status(ram_response_status),.busy(cmi_ddr_busy),.burst_count(DDRAM_BURSTCNT),
        .address(cmi_ddr_address),.dout(DDRAM_DOUT),.dout_ready(cmi_ddr_ready),
        .din(cmi_ddr_din),.be(cmi_ddr_be),.rd(cmi_ddr_rd),.we(cmi_ddr_we));
    assign DDRAM_CLK=clk_sys;
    mister_console_boot bootstrap(.clk(clk_sys),.reset(reset),.start(console_start),
        .cancel(service_request | rdm_active),.read_data(read_data),.busy(boot_busy),
        .active(console_active),.failed(boot_failed),.cpu_reset(boot_reset),
        .write(boot_write),.address(boot_address),.write_data(boot_data));
    mister_diagnostic_runner tests(.clk(clk_sys),.reset(reset),.start(status[10]),
        .cpu_stopped(stopped),.parity_error(parity_error),
        .download(downloading | console_start | (rdm_active && !status[10])),.read_data(read_data),.busy(test_busy),.passed(test_passed),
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
    // Leave Ctrl-D at the head of the input FIFO for the 8085 UART.
    // Rebase both toggles so changing owners neither consumes that byte
    // nor prints a spurious character. Running VAX programs retain Ctrl-D.
    wire enter_rdm=console_active && !boot_busy && !console_halt_l &&
                   console_rx_valid && console_rx_data==8'h04 && !cartridge_downloading;
    reg rx_base=0,tx_base=0;
    always @(posedge clk_sys) begin
        if(reset || service_request) rdm_active<=0;
        else if(!rdm_active && enter_rdm) begin
            rdm_active<=1;
            rx_base<=console_rx_toggle;
            tx_base<=console_tx_toggle;
        end
    end

    wire [7:0] cpu_tape_tx_data,tape_device_data;
    wire cpu_tape_tx_toggle,cpu_tape_rx_toggle,tape_device_valid;
    reg previous_tape_tx=0,previous_tape_rx=0,previous_tape_owner=1;
    reg [7:0] cpu_tape_rx_data=0;
    reg cpu_tape_rx_valid=0;
    wire tape_owner_changed=rdm_active!=previous_tape_owner;
    wire cpu_tape_reset=reset | boot_reset | ram_configuring | tape_owner_changed |
                         cartridge_downloading | media_changed;
    wire cpu_tape_tx_valid=!rdm_active && cpu_tape_tx_toggle!=previous_tape_tx;
    wire cpu_tape_rx_ready=!rdm_active && !cpu_tape_rx_valid && !cpu_tape_reset;
    always @(posedge clk_sys) begin
        previous_tape_owner<=rdm_active;
        previous_tape_tx<=cpu_tape_tx_toggle;
        previous_tape_rx<=cpu_tape_rx_toggle;
        if(rdm_active || cpu_tape_reset) cpu_tape_rx_valid<=0;
        else if(cpu_tape_rx_toggle!=previous_tape_rx) cpu_tape_rx_valid<=0;
        else if(tape_device_valid && cpu_tape_rx_ready) begin
            cpu_tape_rx_data<=tape_device_data;
            cpu_tape_rx_valid<=1;
        end
    end
    reg [4:0] usec_divider=0;
    always @(posedge clk_sys) usec_divider<=usec_divider==24 ? 0 : usec_divider+1'b1;
    ka750_system #(.FP750_CONTROL(FP750_CONTROL),.PANEL_INPUTS(1),.CONSOLE(1),.MAIN_RAM(1),.PCS_INSTALLED(PCS_INSTALLED)) machine(
        .ram_bytes(ram_bytes),.memory_power_reset(asynchronous_reset | ram_reconfigure),.boot_rom_early(status[18]),
        .disk_blocks(disk_blocks),.disk_change(img_mounted[1]),.disk_lba(disk_lba),
        .target_blocks(target_blocks),.target_change(img_mounted[2]),.target_locked(target_locked || !status[20]),
        .disk_locked(disk_locked || !status[19]),
        .disk_unit(disk_unit),.target_write(target_write),.target_byte(sd_buff_din[2]),
        .disk_rd(disk_rd),.disk_ack(disk_unit ? sd_ack[2] : sd_ack[1]),.disk_offset(sd_buff_addr),
        .disk_wr(sd_buff_wr),.disk_byte(sd_buff_dout),
        .ram_request(ram_request),.ram_write(ram_write),
        .ram_word_address(ram_word_address),.ram_write_data(ram_write_data),
        .ram_byte_enable(ram_byte_enable),.ram_ready(ram_ready),.ram_read_data(ram_read_data),
        .ram_response_status(ram_response_status),.ram_read_checks(ram_read_checks),.ram_disable_ecc(ram_disable_ecc),
        .console_rx_data(console_rx_data),.console_rx_valid(console_rx_valid && !rdm_active && !enter_rdm),
        .console_tx_ready(console_tx_ready),.console_rx_toggle(console_rx_toggle),
        .console_tx_toggle(console_tx_toggle),.console_tx_data(console_tx_data),
        .console_halt_l(console_halt_l),.usec_clk_h(usec_divider<12),
        .tape_rx_data(cpu_tape_rx_data),.tape_rx_valid(cpu_tape_rx_valid),.tape_tx_ready(1'b1),
        .tape_rx_toggle(cpu_tape_rx_toggle),.tape_tx_toggle(cpu_tape_tx_toggle),.tape_tx_data(cpu_tape_tx_data),
        .panel_boot_h(panel_boot), .panel_start_h(panel_start), .panel_lock_h(panel_lock),
        .reference_osc(oscillator_divider[3]), .host_clk(clk_sys),
        .reset(reset | test_reset | boot_reset | ram_configuring), .write(rdm_active ? rdm_write : boot_busy ? boot_write : test_busy ? test_write : write),
        .address(machine_address), .write_data(rdm_active ? rdm_write_data : boot_busy ? boot_data : test_busy ? test_data : write_data),
        .host_read_data(read_data), .debug_cs(cs), .debug_wbus(wbus),
        .debug_mbus(mbus), .debug_cmi(cmi), .debug_wh(wh), .debug_stopped(stopped),
        .debug_parity(parity_error), .debug_b_clock(b_clock), .debug_m_clock(m_clock)
    );
    mister_rdm_system #(.TAPE_CHARACTER_CYCLES(RDM_TAPE_CHARACTER_CYCLES),.TAPE_TURNAROUND_CYCLES(RDM_TAPE_TURNAROUND_CYCLES)) rdm(
        .clk(clk_sys),.reset(rdm_reset),.panel_boot(panel_boot),.panel_start(panel_start),
        .panel_lrd(panel_lrd),.panel_lock(panel_lock),.panel_init_l(panel_init_l),
        .parity_error(parity_error),.cpu_running(console_active && console_halt_l),
        .maintenance_clock_stopped(stopped),
        .address(rdm_address),.write_data(rdm_write_data),.write(rdm_write),.machine_read(read_data),
        .terminal_rx_data(console_rx_data),.terminal_rx_valid(rdm_active && console_rx_valid),
        .terminal_tx_ready(rdm_active && console_tx_ready),
        .terminal_rx_toggle(rdm_rx_toggle),.terminal_tx_toggle(rdm_tx_toggle),.terminal_tx_data(rdm_tx_data),
        .media_request(media_request),.media_address(media_address),.media_ready(media_ready),.media_data(media_data),
        .cartridge_present(cartridge_present),.tape_error(rdm_tape_error),.tape_reads(rdm_tape_reads),.tape_motion(rdm_tape_motion),
        .cpu_tape_select(!rdm_active),.cpu_tape_reset(cpu_tape_reset),.cpu_tape_tx_valid(cpu_tape_tx_valid),
        .cpu_tape_tx_data(cpu_tape_tx_data),.cpu_tape_rx_ready(cpu_tape_rx_ready),
        .cpu_tape_rx_valid(tape_device_valid),.cpu_tape_rx_data(tape_device_data),
        .debug_pc(rdm_pc),.fault(rdm_fault));
    wire [121:0] display_status;
    mister_status_capture display_capture(.clk(clk_sys),
        .asynchronous_data({cs,wbus,mbus,cmi,parity_error,stopped,b_clock,m_clock,read_data}),
        .stable_data(display_status));
    // The related 65 MHz PLL output supplies the XGA video timebase.
    // The CPU, RDM and their maintenance timing retain the 25 MHz clock.
    wire ce=1'b1;
    wire [10:0] x;
    wire [9:0] y;
    wire visible,raw_hs,raw_vs;
    mister_video_timing raster(.clk(clk_video),.reset(!pll_locked),.x(x),.y(y),
        .visible(visible),.hs(raw_hs),.vs(raw_vs));
    assign CLK_VIDEO=clk_video;
    assign CE_PIXEL=ce;
    // Legacy bus monitor coordinates; the front panel and paper render natively.
    wire [9:0] art_x=(x*5)>>3,art_y=(y*5)>>3;
    wire [1:0] video_boot,video_action;
    wire [2:0] video_key;
    wire video_power,video_parity,video_reset,video_remote,video_present,video_loading,video_run_known,video_run_lamp,video_tape_motion;
    wire [4:0] video_label;
    mister_video_snapshot #(.WIDTH(21)) panel_snapshot(.source_clk(clk_sys),.pixel_clk(clk_video),
        .data({status[3:2],status[5:4],status[8:6],panel_power,display_status[11],!panel_init_l,
               panel_remote,cartridge_present,cartridge_downloading,rdm_tape_motion,cartridge_label,
               console_active && !boot_busy && !boot_failed,console_halt_l}),
        .stable_data({video_boot,video_action,video_key,video_power,video_parity,video_reset,
                      video_remote,video_present,video_loading,video_tape_motion,video_label,video_run_known,video_run_lamp}));
    wire [23:0] panel_rgb;
    vax750_panel_video panel_video(.clk(clk_video),.x(x),.y(y),
        .boot_position(video_boot),.action_position(video_action),.key_position(video_key),
        .power_on(video_power),.parity_error(video_parity),.reset_pressed(video_reset),.remote_enabled(video_remote),
        .cartridge_present(video_present),.cartridge_loading(video_loading),.tape_motion(video_tape_motion),.cartridge_label(video_label),
        .run_known(video_run_known),.run_lamp(video_run_lamp),.rgb(panel_rgb));
    wire [121:0] video_status;
    wire [31:0] video_wh;
    wire [15:0] video_host_address,video_fail_address;
    wire video_busy,video_passed,video_failed,video_monitor_power,video_downloading,video_file_loaded;
    wire [26:0] video_file_bytes;
    wire [6:0] video_checks;
    wire [7:0] video_expected,video_received,video_mask;
    mister_video_snapshot #(.WIDTH(250)) monitor_snapshot(.source_clk(clk_sys),.pixel_clk(clk_video),
        .data({display_status,display_wh,machine_address,test_address,test_busy,test_passed,test_failed,
               panel_power,downloading,file_loaded,file_bytes,test_checks,test_expected,test_received,test_mask}),
        .stable_data({video_status,video_wh,video_host_address,video_fail_address,video_busy,video_passed,video_failed,
                      video_monitor_power,video_downloading,video_file_loaded,video_file_bytes,video_checks,video_expected,video_received,video_mask}));
    wire [23:0] console_rgb;
    mister_console_video console(.clk(clk_video),.x(art_x),.y(art_y),.status(video_status),.wh(video_wh),
        .host_address(video_host_address),.fail_address(video_fail_address),.busy(video_busy),
        .passed(video_passed),.failed(video_failed),.power_on(video_monitor_power),.loading(video_downloading),
        .file_loaded(video_file_loaded),.file_bytes(video_file_bytes),.checks(video_checks),
        .expected(video_expected),.received(video_received),.mask(video_mask),.rgb(console_rgb));
    wire [23:0] terminal_rgb;
    wire terminal_reset=reset | boot_reset | test_reset;
    wire [7:0] remote_data;
    wire remote_valid,remote_ready,remote_tx_ready,paper_ready;
    wire [7:0] active_data=rdm_active ? rdm_tx_data : console_tx_data;
    wire active_toggle=rdm_active ? (rdm_tx_toggle ^ tx_base) : console_tx_toggle;
    assign console_tx_ready=paper_ready && remote_tx_ready;
    mister_remote_uart remote(.clk(clk_sys),.reset(terminal_reset || !(console_active || rdm_active)),
        .rxd(UART_RXD),.txd(UART_TXD),.tx_data(active_data),.tx_toggle(active_toggle),
        .tx_ready(remote_tx_ready),.rx_valid(remote_valid),.rx_data(remote_data),
        .rx_ready(remote_ready),.error());
    mister_terminal terminal(.clk(clk_sys),.reset(terminal_reset),
        .pixel_clk(clk_video),
        .columns_132(status[17]),
        .rdm_active(rdm_active),.cartridge_present(cartridge_present),.tape_fault(rdm_tape_error || rdm_fault),
        .active(console_active || rdm_active),.starting(boot_busy),.failed(boot_failed),.ps2_key(ps2_key),
        .tx_data(active_data),.tx_toggle(active_toggle),.rx_toggle(rdm_active ? (rdm_rx_toggle ^ rx_base) : console_rx_toggle),
        .serial_valid(remote_valid),.serial_data(remote_data),.serial_ready(remote_ready),
        .tx_ready(paper_ready),.rx_valid(console_rx_valid),.rx_data(console_rx_data),
        .input_overrun(),.x(x),.y(y),.rgb(terminal_rgb));
    reg [3:0] hs_pipe,vs_pipe,de_pipe,panel_pipe;
    reg [23:0] panel_rgb1,console_rgb1,console_rgb2;
    wire video_terminal_active;
    mister_video_snapshot terminal_selector(.source_clk(clk_sys),.pixel_clk(clk_video),
        .data(console_active || rdm_active),.stable_data(video_terminal_active));
    always @(posedge clk_video) begin
        hs_pipe<={hs_pipe[2:0],raw_hs};
        vs_pipe<={vs_pipe[2:0],raw_vs};
        de_pipe<={de_pipe[2:0],visible};
        panel_pipe<={panel_pipe[2:0],y<208};
        panel_rgb1<=panel_rgb;
        console_rgb1<=console_rgb;console_rgb2<=console_rgb1;
    end
    assign VGA_HS=hs_pipe[3], VGA_VS=vs_pipe[3], VGA_DE=de_pipe[3];
    assign {VGA_R,VGA_G,VGA_B}=panel_pipe[3] ? panel_rgb1 : video_terminal_active ? terminal_rgb : console_rgb2;
    assign VIDEO_ARX=13'd4, VIDEO_ARY=13'd3;
    assign VGA_SL=0, VGA_F1=0, VGA_SCALER=0, VGA_DISABLE=0;
    assign HDMI_FREEZE=0, HDMI_BLACKOUT=0, HDMI_BOB_DEINT=0;
    assign AUDIO_L=0, AUDIO_R=0, AUDIO_S=0, AUDIO_MIX=0;
    assign LED_USER=parity_error;
    assign LED_DISK=0, LED_POWER={1'b1,!stopped}, BUTTONS=0;
    assign ADC_BUS='z;
    assign USER_OUT='1;
    assign UART_RTS=0, UART_DTR=0;
    assign {SD_SCK,SD_MOSI,SD_CS}='z;
    assign {SDRAM_DQ,SDRAM_A,SDRAM_BA,SDRAM_CLK,SDRAM_CKE,SDRAM_DQML,
            SDRAM_DQMH,SDRAM_nWE,SDRAM_nCAS,SDRAM_nRAS,SDRAM_nCS}='z;
endmodule
