`timescale 1ns/1ps
// Synthesizable integration boundary derived from the diagnostic fixture.
// Functional RDM/UBI subset; no 8085, PCS, memory slave or peripheral devices.
module ka750_system(
    input reference_osc, host_clk, reset, write,
    input [15:0] address,
    input [7:0] write_data,
    output [7:0] host_read_data,
    output [13:0] debug_cs,
    output [31:0] debug_wbus, debug_mbus, debug_cmi,
    output debug_stopped, debug_parity, debug_b_clock, debug_m_clock
);
    reg [3:0] fault=0;
    reg init_fixture=0;
    wire mic_mode=1;
    wire rom_mode=1;
    wire [79:0] ccs_word;
    wire [13:0] cs_address;
    wire [13:0] ccs_address_drive;
    wire ccs_hnext_par;
    reg mic_start_reset=0;
    wire [31:0] mic_mbus_drive, mic_wbus_drive, dpm_mbus_drive;
    wire [31:0] external_mbus=mic_mode ? mic_mbus_drive : 32'hffffffff;
    wire [31:0] shared_mbus=dpm_mbus_drive & external_mbus;
    wire [31:0] external_wbus;
    wire [15:0] mic_xbuf;
    wire [31:0] cmi_local_data;
    wire [1:0] cmi_local_status;
    wire cmi_local_dbbz_l, cmi_local_hold_l;
    wire [15:8] dpm_xbuf;
    wire mic_msrc_xb,mic_utrap_l,mic_stall,mic_dest_inh_l,mic_mbus15;
    wire [3:0] mic_vector;
    wire dpm_phase1,dpm_service,dpm_m_en,dpm_d_en,dpm_dst,dpm_cm,dpm_osr,dpm_ird1,dpm_fetch,dpm_mcs;
    wire [1:0] dpm_size,dpm_isize;
    wire cstore_mode=1, literal_mode=1;
    wire [31:0] dpm_wbus;
    wire [31:0] resolved_wbus;
    reg [31:0] wbus_stuck_low=0, wbus_stuck_high=0;
    wire [31:0] wd_data;
    wire wd_manual_enable, cf_drive_wbus, wd_write_valid;
    reg [31:0] wd_stuck_low=0, wd_stuck_high=0;
    wire [31:0] wd_drive_data=(wd_data & ~wd_stuck_low) | wd_stuck_high;
    wire [31:0] rdm_wbus_drive = fault==12 ? 32'hffffffff :
        (cf_drive_wbus || wd_manual_enable) ? wd_drive_data : 32'hffffffff;
    assign external_wbus=rdm_wbus_drive & (mic_mode ? mic_wbus_drive : 32'hffffffff);
    wire mic_destination_inhibit_l = fault==13 ? 1'b0 : fault==14 ? 1'bz : 1'b1;
    assign resolved_wbus=((dpm_wbus & external_wbus) & ~wbus_stuck_low) | wbus_stuck_high;
    wire cf_stop_clock, cf_trace_enable, exec_read_valid;
    wire [7:0] exec_read_data;
    wire [31:0] holding;
    wire [5:0] execute_pointer;
    reg [79:0] stuck_low=0, stuck_high=0;
    wire [7:0] dcs_control;
    wire [79:0] physical_word, mapped_word;
    reg [6:0] tie_a=0, tie_b=0;
    reg tie_enable=0;
    wire [79:0] selected_word = rom_mode && cs_address<14'h1800 ? ccs_word : mapped_word;
    wire [79:0] base_word = cstore_mode ? ((selected_word & ~stuck_low) | stuck_high) : 80'h80000000000000000000;
    reg [79:0] control_word;
    always @* begin
        control_word=base_word;
        if(tie_enable) begin
            control_word[tie_a]=base_word[tie_a] & base_word[tie_b];
            control_word[tie_b]=base_word[tie_a] & base_word[tie_b];
        end
    end
    wire [7:0] control_file;
    wire store_write_valid;
    wire rd_write_valid;
    wire cs_par_error;
    reg front_parity=0;
    reg [8:0] ubi_bus_fpa;
    reg [7:0] high_next;
    wire [7:0] read_data, rd_control;
    wire [7:0] wd_read_data;
    wire wd_read_valid;
    wire read_valid, write_valid, clock_stopped, dc_low;
    wire [1:0] requested_clk_ctrl;
    wire [1:0] clk_ctrl_h = cf_stop_clock ? 2'b00 : fault==1 ? 2'b11 :
        fault==6 && requested_clk_ctrl==1 ? 2'b00 :
        fault==7 && requested_clk_ctrl==2 ? 2'b00 :
        fault==10 && requested_clk_ctrl==1 ? 2'b11 : requested_clk_ctrl;
    wire cpu_osc = fault==2 ? 1'b0 : reference_osc;
    // UBI DC LOW->MSEQ INIT boundary adapter, not a full UBI power sequencer.
    wire mseq_init_l = ~(reset | (dc_low && fault!=3));
    wire b_clk_l, m_clk_l, disable_hi_next_h;
    wire micro_addr_inh_l;
    wire [13:0] dpm_address_drive, rdm_address_drive;
    // Comet models released open-collector CS address drivers as logic 1.
    wire [13:0] next_address_drive = literal_mode && !disable_hi_next_h ?
        {high_next,6'h3f} : 14'h3fff;
    assign cs_address = dpm_address_drive & rdm_address_drive & next_address_drive &
        (rom_mode ? ccs_address_drive : 14'h3fff) &
        (fault==8 ? 14'h3ffe : 14'h3fff);
    wire trace_m_clk_l = fault==9 ? 1'b1 : m_clk_l;
    // DPM21 E58/E50: DISABLE HI NEXT at scan position 1C, MSEQ INIT L at 27.
    // Other boards' visibility bits are outside this fixture and remain X.
    wire [39:0] visibility;
    assign visibility[27:0] = 28'bx;
    assign visibility[28] = fault==4 ? 1'b0 : fault==5 ? 1'bx : disable_hi_next_h;
    assign visibility[38:29] = 10'bx;
    assign visibility[39] = mseq_init_l;
    // UBI03 E2/E4 latch BUS/FPA on M CLOCK and use EVEN output of 74S280.
    // CCS high-NEXT parity is a separate, latched external board contribution.
    always @(posedge m_clk_l) begin
        ubi_bus_fpa <= control_word[24:16];
        high_next <= control_word[13:6];
    end
    wire ubi_busf_par = ~^ubi_bus_fpa;
    wire hnext_par = rom_mode ? ccs_hnext_par : ~^high_next;
    always @(posedge b_clk_l or posedge dc_low or posedge reset) begin
        if(reset || dc_low) front_parity <= 0;
        else if(dcs_control[3]) front_parity <= front_parity | cs_par_error;
    end
`ifdef KA750_ROM
    ccs ccs_board(.cs_addr_h(cs_address),.cs_addr_out_h(ccs_address_drive),
        .m_clk_l(m_clk_l),.dis_hi_next_h(disable_hi_next_h),.cs_hnext_par_h(ccs_hnext_par),
        .cs_next_h(ccs_word[13:0]),
        .cs_jsr_h(ccs_word[14]),
        .cs_clkx_h(ccs_word[15]),
        .cs_fpa_h(ccs_word[19:16]),
        .cs_bus_h(ccs_word[24:20]),
        .cs_wctrl_h(ccs_word[30:25]),
        .cs_cc_h(ccs_word[32:31]),
        .cs_istrm_h(ccs_word[33]),
        .cs_rsrc_h(ccs_word[39:34]),
        .cs_dtype_h(ccs_word[41:40]),
        .cs_but_h(ccs_word[47:42]),
        .cs_alpctl_h(ccs_word[57:48]),
        .cs_rot_h(ccs_word[63:58]),
        .cs_msrc_h(ccs_word[68:64]),
        .cs_spw_h(ccs_word[70:69]),
        .cs_miscctl_h(ccs_word[75:71]),
        .cs_lit_h(ccs_word[77:76]),
        .cs_par_h(ccs_word[79:78]));
`else
    assign ccs_word={80{1'bx}};
    assign ccs_address_drive=14'h3fff;
    assign ccs_hnext_par=1'bx;
`endif
    // ECKAA START_EXECUTION uses F801 for the initial word while forcing
    // CS base 1800. This is the functional RDM boundary, not its full netlist.
    wire [5:0] dcs_pointer;
    wire [13:0] dcs_read_address=!micro_addr_inh_l ? {cs_address[13:6],dcs_pointer} : cs_address;
    rdm_control_store dcs(.host_clk(host_clk),.reset(reset),.write(write),
        .address(address),.write_data(write_data),.cs_address(dcs_read_address),
        .trace_enable(dcs_control[2]),.write_valid(store_write_valid),
        .physical_word(physical_word),.control_file(control_file),.read_pointer(dcs_pointer));
    rdm_control_store_pins pins(physical_word,mapped_word);
    rdm_microcycle_control execution(
        .host_clk(host_clk),.reset(reset),.enabled(literal_mode),
        .capture_enable(fault!=11),.write(write),
        .address(address),.write_data(write_data),.m_clk_l(m_clk_l),
        .cs_address(cs_address),.control_file(control_file),.dcs_control(dcs_control),
        .wbus(resolved_wbus),.stop_clock(cf_stop_clock),.trace_enable(cf_trace_enable),
        .read_data(exec_read_data),.read_valid(exec_read_valid),.holding(holding),
        .execute_pointer(execute_pointer),.drive_wbus(cf_drive_wbus));
    rdm_wbus_registers wd_registers(.clk(host_clk),.reset(reset),.write(write),
        .address(address),.write_data(write_data),.read_data(wd_read_data),.read_valid(wd_read_valid),
        .write_valid(wd_write_valid),.wbus_in(resolved_wbus),.wbus_data(wd_data),
        .wbus_enable(wd_manual_enable),.maintenance_control());
    rdm_clock_registers rdm(
        .host_clk(host_clk), .reset(reset), .write(write), .address(address),
        .write_data(write_data), .read_data(read_data), .read_valid(read_valid),
        .write_valid(rd_write_valid), .reference_osc(reference_osc), .b_clk_l(b_clk_l),
        .m_clk_l(trace_m_clk_l), .cf_trace_enable(cf_trace_enable), .cs_address(cs_address), .vbus_parallel(visibility),
        .clk_ctrl_h(requested_clk_ctrl), .dc_low(dc_low), .rd_control(rd_control),
        .clock_stopped(clock_stopped), .micro_addr_inh_l(micro_addr_inh_l),
        .address_drive(rdm_address_drive), .dcs_control(dcs_control));
    assign write_valid = rd_write_valid | wd_write_valid | (cstore_mode && store_write_valid);
    ka750_mic mic(
        .sac_reset_h(reset | mic_start_reset),.b_clk_l(mic_mode ? b_clk_l : 1'b1),.dpm_mcs_tmp_l(dpm_mcs),
        .dpm_phase1_h(dpm_phase1),.dpm_do_service_l(dpm_service),
        .dpm_m_clk_en_h(dpm_m_en),.dpm_d_clk_en_h(dpm_d_en),.dpm_dst_rmode_h(dpm_dst),
        .dpm_d_size_h(dpm_size),.dpm_mseq_init_l(mseq_init_l),.cs_parity_error_h(mic_mode ? cs_par_error : 1'b0),
        .fp_res_op_l(1'b1),.ubi_force_tb_pe_l(1'b1),.ubi_force_cache_pe_l(1'b1),
        .micro_vector_h(mic_vector),.cs_msrc_h(control_word[68:64]),
        .cs_wctrl_h(control_word[30:25]),.cs_bus_h(control_word[24:20]),
        .mbus_l(shared_mbus),.mbus_out_l(mic_mbus_drive),.wbus_h(resolved_wbus),.wbus_out_h(mic_wbus_drive),
        .ubi_int_grant_h(1'b0),.dpm_psl_cm_h(dpm_cm),.dpm_ld_osr_l(dpm_osr),
        .xbuf_out_h(mic_xbuf),.xbuf_h(dpm_xbuf),.msrc_xb_h(mic_msrc_xb),.utrap_l(mic_utrap_l),
        .dpm_ird1_h(dpm_ird1),.ubi_rtut_dinh_l(1'b1),
        .cmi_wait_l(1'b1),.cmi_data_h(rom_mode ? cmi_local_data : 32'hffffffff),.cmi_arb_l(8'hff),
        .cmi_data_out_h(cmi_local_data),.cmi_status_out_l(cmi_local_status),
        .cmi_dbbz_out_l(cmi_local_dbbz_l),.cmi_hold_out_l(cmi_local_hold_l),
        .cmi_dbbz_l(rom_mode ? cmi_local_dbbz_l : 1'b1),
        .cmi_hold_l(rom_mode ? cmi_local_hold_l : 1'b1),
        .cmi_status_l(rom_mode ? cmi_local_status : 2'b11),.ubi_cmi_ub_inh_l(1'b1),
        .dpm_instr_fetch_h(dpm_fetch),.dpm_isize_l(dpm_isize),.latched_mbus15_l(mic_mbus15),
        .sncd_ub_h(1'b0),.mem_stall_h(mic_stall),.gen_dest_inh_l(mic_dest_inh_l));
    ka750_dpm dpm(
        .sac_reset_h(reset),
        .phase_1_h(dpm_phase1),.do_service_l(dpm_service),.m_clk_enable_h(dpm_m_en),
        .d_clk_enable_h(dpm_d_en),.dst_rmode_h(dpm_dst),.d_size_h(dpm_size),
        .psl_cm_h(dpm_cm),.ld_osr_l(dpm_osr),.ird1_h(dpm_ird1),.instr_fetch_h(dpm_fetch),
        .isize_l(dpm_isize),.mcs_tmp_l(dpm_mcs),.mbus_l_out(dpm_mbus_drive),.xbuf_out_h(dpm_xbuf),
        .cs_addr_in_h(cs_address),
        .ubi_busf_par_h(ubi_busf_par),
        .micro_vector_h(mic_mode ? mic_vector : 4'b0),
        .mseq_init_l(mseq_init_l),
        .micro_addr_inh_l(micro_addr_inh_l),
        .xbuf_h(mic_mode ? mic_xbuf : 16'b0),
        .con_halt_l(1'b1),
        .fpa_present_l(1'b1),
        .sync_aclo_h(1'b0),
        .fp_boot_h(2'b0),
        .fp_start_h(2'b0),
        .mic_latched_mbus_15_l(mic_mode ? mic_mbus15 : 1'b1),
        .int_pend_l(1'b1),
        .fpa_enabled_l(1'b1),
        .frnt_pnl_lock_h(1'b0),
        .prev_dest_inh_l(1'b1),
        .cs_but_h(control_word[47:42]),
        .cs_dtype_h(control_word[41:40]),
        .cs_msrc_h(control_word[68:64]),
        .cs_rsrc_h(control_word[39:34]),
        .cs_rot_h(control_word[63:58]),
        .cs_alpctl_h(control_word[57:48]),
        .cs_spw_h(control_word[70:69]),
        .cs_par_h(control_word[79:78]),
        .cs_hnext_par_h(hnext_par),
        .cs_cc_h(control_word[32:31]),
        .cs_istrm_h(control_word[33]),
        .cs_lit_h(control_word[77:76]),
        .cs_misc_ctl_h(control_word[75:71]),
        .cs_clkx_h(control_word[15]),
        .cs_next_h(control_word[5:0]),
        .cs_jsr_h(control_word[14]),
        .cs_wctrl_h(control_word[30:25]),
        .cpu_osc_in_h(cpu_osc),
        .mic_mem_stall_h(mic_mode ? mic_stall : 1'b0),
        .wbus_h_in(external_wbus),
        .mbus_l_in(external_mbus),
        .msrc_xb_h(mic_mode ? mic_msrc_xb : 1'b0),
        .mic_utrap_l(mic_mode ? mic_utrap_l : 1'b1),
        .gen_dest_inh_l(mic_mode ? mic_dest_inh_l : mic_destination_inhibit_l), // Standalone boundary only when MIC is disconnected
        .fpa_trap_l(1'b1),
        .fpa_stall_l(1'b1),
        .clk_ctrl_h(clk_ctrl_h),
        .wcs_present_l(1'b1),
        .b_clk_l(b_clk_l),
        .m_clk_l(m_clk_l),
        .cs_addr_h(dpm_address_drive),
        .disable_hi_next_h(disable_hi_next_h),
        .cs_par_err_h(cs_par_error),
        .wbus_h_out(dpm_wbus)
    );
    assign host_read_data = exec_read_valid ? exec_read_data :
        read_valid ? read_data : wd_read_valid ? wd_read_data : 8'hff;
    assign debug_cs=cs_address;
    assign debug_wbus=resolved_wbus;
    assign debug_mbus=shared_mbus;
    assign debug_cmi=cmi_local_data;
    assign debug_stopped=clock_stopped;
    assign debug_parity=front_parity;
    assign debug_b_clock=b_clk_l;
    assign debug_m_clock=m_clk_l;
endmodule
