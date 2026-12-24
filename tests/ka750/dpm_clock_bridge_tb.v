`timescale 1ns/1ps
module dpm_clock_bridge_tb;
    reg reference_osc=0;
    always #5 reference_osc=~reference_osc;
    reg host_clk=0, reset=0, write=0;
    reg [15:0] address=0;
    reg [7:0] write_data=0;
    reg [3:0] fault=0;
    reg init_fixture=0;
    reg mic_mode=0;
    reg rom_mode=0;
    wire [79:0] ccs_word;
    wire [13:0] cs_address;
    wire [13:0] ccs_address_drive;
    wire ccs_hnext_par;
    reg mic_start_reset=0;
    wire [31:0] console_wbus,timer_wbus,psl_wbus;
    wire timer_service;
    wire console_halt_l;
`ifdef KA750_CONSOLE
    reg [7:0] console_rx_data=0;
    reg console_rx_valid=0;
    wire console_rx_toggle,console_tx_toggle;
    wire [7:0] console_tx_data;
    reg console_previous_rx=0,console_previous_tx=0;
    reg [7:0] console_output[0:8191];
    integer console_output_count=0,console_output_read=0;
    always @(negedge reference_osc) begin
        if(reset) begin console_previous_rx=0;console_previous_tx=0;console_rx_valid=0;end
        else begin
            if(console_rx_toggle!==console_previous_rx) begin
                console_rx_valid=0;console_previous_rx=console_rx_toggle;
            end
            if(console_tx_toggle!==console_previous_tx) begin
                if(console_output_count>=8192) $fatal(1,"Console output overflow");
                console_output[console_output_count]=console_tx_data;
                console_output_count=console_output_count+1;console_previous_tx=console_tx_toggle;
            end
        end
    end
`else
    assign console_wbus=32'hffffffff;
    assign timer_wbus=32'hffffffff;
    assign psl_wbus=32'hffffffff;
    assign timer_service=0;
    assign console_halt_l=1;
`endif
    wire [31:0] mic_mbus_drive, mic_wbus_drive, dpm_mbus_drive;
    wire [31:0] external_mbus=mic_mode ? mic_mbus_drive : 32'hffffffff;
    wire [31:0] shared_mbus=dpm_mbus_drive & external_mbus;
    wire [31:0] external_wbus;
    wire [15:0] mic_xbuf;
    wire [1:0] cmi_local_status;
    wire cmi_local_dbbz_l, cmi_local_hold_l;
    wire [31:0] cmi_local_data,cmi_mic_drive;
    wire [1:0] cmi_mic_status;
    wire cmi_mic_dbbz,cmi_mic_hold;
`ifdef KA750_MEMORY
    wire [31:0] memory_drive,mem_wdata,mem_rdata;
    wire memory_dbbz,mem_request,mem_write,mem_ready;
    wire [1:0] memory_status,mem_response;
    wire [21:0] mem_address;
    wire [3:0] mem_mask;
    reg [23:0] ram_bytes=24'h200000;
    assign cmi_local_data=cmi_mic_drive & memory_drive;
    assign cmi_local_dbbz_l=cmi_mic_dbbz & memory_dbbz;
    assign cmi_local_status=cmi_mic_status & memory_status;
`else
    assign cmi_local_data=cmi_mic_drive;
    assign cmi_local_dbbz_l=cmi_mic_dbbz;
    assign cmi_local_status=cmi_mic_status;
`endif
    assign cmi_local_hold_l=cmi_mic_hold;
    wire [15:8] dpm_xbuf;
    wire mic_msrc_xb,mic_utrap_l,mic_stall,mic_dest_inh_l,mic_mbus15;
    wire [3:0] mic_vector;
    wire dpm_phase1,dpm_service,dpm_m_en,dpm_d_en,dpm_dst,dpm_cm,dpm_osr,dpm_ird1,dpm_fetch,dpm_mcs;
    wire [1:0] dpm_size,dpm_isize;
    reg cstore_mode=0, literal_mode=0;
    wire [31:0] dpm_wbus;
    wire [31:0] resolved_wbus;
    reg [31:0] wbus_stuck_low=0, wbus_stuck_high=0;
    wire [31:0] wd_data;
    wire wd_manual_enable, cf_drive_wbus, wd_write_valid;
    reg [31:0] wd_stuck_low=0, wd_stuck_high=0;
    wire [31:0] wd_drive_data=(wd_data & ~wd_stuck_low) | wd_stuck_high;
    wire [31:0] rdm_wbus_drive = fault==12 ? 32'hffffffff :
        (cf_drive_wbus || wd_manual_enable) ? wd_drive_data : 32'hffffffff;
    assign external_wbus=console_wbus & timer_wbus & psl_wbus & rdm_wbus_drive & (mic_mode ? mic_wbus_drive : 32'hffffffff);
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
    wire read_valid, write_valid, clock_stopped, dc_low;
    wire [1:0] requested_clk_ctrl;
    wire [1:0] clk_ctrl_h = cf_stop_clock ? 2'b00 : fault==1 ? 2'b11 :
        fault==6 && requested_clk_ctrl==1 ? 2'b00 :
        fault==7 && requested_clk_ctrl==2 ? 2'b00 :
        fault==10 && requested_clk_ctrl==1 ? 2'b11 : requested_clk_ctrl;
    wire cpu_osc = fault==2 ? 1'b0 : reference_osc;
    // UBI DC LOW->MSEQ INIT boundary adapter, not a full UBI power sequencer.
    wire mseq_init_l = ~(init_fixture | (dc_low && fault!=3));
    wire b_clk_l, m_clk_l, disable_hi_next_h;
    // UBI15 E28 D0/Q0, same input and clock as the FPGA system.
    reg prev_dest_inh_l=1'b1;
    always @(posedge m_clk_l) prev_dest_inh_l <= mic_mode ? mic_dest_inh_l : 1'b1;
    wire micro_addr_inh_l;
    wire [13:0] dpm_address_drive, rdm_address_drive;
    // Comet models released open-collector CS address drivers as logic 1.
    wire [13:0] next_address_drive = literal_mode && !disable_hi_next_h ?
        {high_next,6'h3f} : 14'h3fff;
    assign cs_address = dpm_address_drive & rdm_address_drive & next_address_drive &
        (rom_mode ? ccs_address_drive : 14'h3fff) &
        (fault==8 ? 14'h3ffe : 14'h3fff);
    wire trace_m_clk_l = fault==9 ? 1'b1 : m_clk_l;
`ifdef KA750_CONSOLE
    ka750_psl psl_device(.reset(!mseq_init_l),.m_clk_l(m_clk_l),.b_clk_l(b_clk_l),
        .d_clk_enable_h(dpm_d_en),.cs_wctrl_h(control_word[30:25]),
        .wbus_h(resolved_wbus),.wbus_out_h(psl_wbus),.proc_init_l(1'b1),
        .do_service_l(1'b1),.utrap_l(1'b1),.pte_check_or_probe_h(1'b0),.uvector_branch_h(1'b0),
        .power_fail_l(1'b1),.write_error_l(1'b1),.corrected_data_l(1'b1),
        .timer_int_l(1'b1),.serial_int_l(1'b1),.bus_request_h(4'b0));
    ka750_timer timer(.reset(reset | !mseq_init_l | !mic.proc_init_l),
        .m_clk_l(m_clk_l),.b_clk_l(b_clk_l),.d_clk_enable_h(dpm_d_en),
        .usec_clk_h(reference_osc),.cs_wctrl_h(control_word[30:25]),
        .wbus_h(resolved_wbus),.wbus_out_h(timer_wbus),.service_h(timer_service),.timer_int_l());
    ka750_console console(.reset(~mseq_init_l),.m_clk_l(m_clk_l),.b_clk_l(b_clk_l),
        .d_clk_enable_h(dpm_d_en),.instr_fetch_h(dpm_fetch),.panel_lock_h(1'b0),.tape_select(1'b0),
        .cs_wctrl_h(control_word[30:25]),.wbus_h(resolved_wbus),.wbus_out_h(console_wbus),
        .rx_data(console_rx_data),.rx_valid(console_rx_valid),.tx_ready(1'b1),
        .rx_toggle(console_rx_toggle),.tx_toggle(console_tx_toggle),.tx_data(console_tx_data),
        .con_halt_l(console_halt_l),.debug_crar());
`endif
`ifdef KA750_MEMORY
    ka750_cmi_ram main_ram(.clk(reference_osc),.reset(reset),.b_clk_l(b_clk_l),.ram_bytes(ram_bytes),
        .cmi_data_h(cmi_local_data),.master_dbbz_l(cmi_mic_dbbz),.data_out_h(memory_drive),
        .dbbz_out_l(memory_dbbz),.status_out_l(memory_status),.request(mem_request),
        .write_enable(mem_write),.word_address(mem_address),.write_data(mem_wdata),.byte_enable(mem_mask),
        .ready(mem_ready),.read_data(mem_rdata),.response_status(mem_response),.transactions());
    cmi_test_ram backing(.clk(reference_osc),.reset(reset),.request(mem_request),.write_enable(mem_write),
        .word_address(mem_address),.write_data(mem_wdata),.byte_enable(mem_mask),
        .ready(mem_ready),.read_data(mem_rdata),.response_status(mem_response));
`endif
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
    wire [13:0] dcs_read_address=mic_mode && !micro_addr_inh_l ? {cs_address[13:6],dcs.pointer} : cs_address;
    rdm_control_store dcs(.host_clk(host_clk),.reset(reset),.write(write),.m_clk_l(m_clk_l),.sequential_execution(1'b0),
        .address(address),.write_data(write_data),.cs_address(dcs_read_address),
        .trace_enable(dcs_control[2]),.strobe_inhibit(1'b0),.trace_write_address(14'b0),.write_valid(store_write_valid),
        .physical_word(physical_word),.control_file(control_file),.read_pointer());
    rdm_control_store_pins pins(physical_word,mapped_word);
    rdm_microcycle_control execution(
        .host_clk(host_clk),.reset(reset),.enabled(literal_mode),
        .strobe_inhibit(1'b0),
        .capture_enable(fault!=11),.write(write),
        .address(address),.write_data(write_data),.m_clk_l(m_clk_l),
        .cs_address(cs_address),.control_file(control_file),.dcs_control(dcs_control),
        .wbus(resolved_wbus),.stop_clock(cf_stop_clock),.trace_enable(cf_trace_enable),
        .read_data(exec_read_data),.read_valid(exec_read_valid),.holding(holding),
        .execute_pointer(execute_pointer),.drive_wbus(cf_drive_wbus));
    rdm_wbus_registers wd_registers(.clk(host_clk),.reset(reset),.write(write),
        .address(address),.write_data(write_data),.read_data(),.read_valid(),
        .write_valid(wd_write_valid),.wbus_in(resolved_wbus),.wbus_data(wd_data),
        .wbus_enable(wd_manual_enable),.maintenance_control());
    rdm_clock_registers rdm(
        .host_clk(host_clk), .reset(reset), .write(write), .address(address),
        .write_data(write_data), .read_data(read_data), .read_valid(read_valid),
        .write_valid(rd_write_valid), .reference_osc(reference_osc), .b_clk_l(b_clk_l),
        .m_clk_l(trace_m_clk_l), .cf_trace_enable(cf_trace_enable), .microtrap_l(1'b1),.cf_vbus_load(1'b0), .cs_address(cs_address), .vbus_parallel(visibility),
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
        .micro_vector_h(mic_vector),.cs_msrc_h(mic_mode ? control_word[68:64] : dpm.msrc_h),
        .cs_wctrl_h(mic_mode ? control_word[30:25] : dpm.wctrl_h),.cs_bus_h(mic_mode ? control_word[24:20] : ubi_bus_fpa[8:4]),
        .mbus_l(shared_mbus),.mbus_out_l(mic_mbus_drive),.wbus_h(resolved_wbus),.wbus_out_h(mic_wbus_drive),
        .ubi_int_grant_h(1'b0),.dpm_psl_cm_h(dpm_cm),.dpm_ld_osr_l(dpm_osr),
        .xbuf_out_h(mic_xbuf),.xbuf_h(dpm_xbuf),.msrc_xb_h(mic_msrc_xb),.utrap_l(mic_utrap_l),
        .dpm_ird1_h(dpm_ird1),.ubi_rtut_dinh_l(1'b1),
        .cmi_wait_l(1'b1),.cmi_data_h(rom_mode ? cmi_local_data : 32'hffffffff),.cmi_arb_l(8'hff),
        .cmi_data_out_h(cmi_mic_drive),.cmi_status_out_l(cmi_mic_status),
        .cmi_dbbz_out_l(cmi_mic_dbbz),.cmi_hold_out_l(cmi_mic_hold),
        .cmi_dbbz_l(rom_mode ? cmi_local_dbbz_l : 1'b1),
        .cmi_hold_l(rom_mode ? cmi_local_hold_l : 1'b1),
        .cmi_status_l(rom_mode ? cmi_local_status : 2'b11),.ubi_cmi_ub_inh_l(1'b1),
        .dpm_instr_fetch_h(dpm_fetch),.dpm_isize_l(dpm_isize),.latched_mbus15_l(mic_mbus15),
        .sncd_ub_h(1'b0),.mem_stall_h(mic_stall),.gen_dest_inh_l(mic_dest_inh_l));
    ka750_dpm dpm(.proc_init_l(mic.proc_init_l),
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
        .con_halt_l(console_halt_l),.timer_service_h(timer_service),
        .fpa_present_l(1'b1),
        .sync_aclo_h(1'b0),
        .fp_boot_h(2'b0),
        .fp_start_h(
`ifdef KA750_CONSOLE
            2'b11
`else
            2'b00
`endif
        ),
        .mic_latched_mbus_15_l(mic_mode ? mic_mbus15 : 1'b1),
        .int_pend_l(1'b1),
        .fpa_enabled_l(1'b1),
        .frnt_pnl_lock_h(1'b0),
        .prev_dest_inh_l(prev_dest_inh_l),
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
    // Masks consumed only by the separately compiled register-fault variant.
    reg [31:0] literal_stuck_low=0, literal_stuck_high=0;
    // Read-only activity evidence. SRAM starts unknown; initialization writes
    // use the real DPM/MIC path, never these hierarchical observation paths.
    integer mic_prefetches=0, mic_xb0_loads=0, mic_xb1_loads=0;
    integer mic_stalls=0, mic_proc_inits=0, mic_cmi_cycles=0;
    integer scan_index, invalid_tb_tags, invalid_cache_tags;
    always @(negedge mic.add_reg_ena_l)
        if(mic_mode && !mic.prefetch_l) mic_prefetches=mic_prefetches+1;
    always @(posedge b_clk_l) if(mic_mode) begin
        if(mic.MDP.MDR0.xbs_xb0_en_h) mic_xb0_loads=mic_xb0_loads+1;
        if(mic.MDP.MDR0.xbs_xb1_en_h) mic_xb1_loads=mic_xb1_loads+1;
        if(mic_stall) mic_stalls=mic_stalls+1;
    end
    always @(posedge mic.proc_init_h) if(mic_mode) mic_proc_inits=mic_proc_inits+1;
    always @(negedge mic.ena_cmi_l) if(mic_mode) mic_cmi_cycles=mic_cmi_cycles+1;
    // Optional read-only protocol evidence, restricted to 06B prefetch words.
    // The #1 is only an observation after zero-delay events settle; it never
    // drives a clock, state, bus, reset, stall, or expected diagnostic value.
    reg [4095:0] protocol_csv_path;
    integer protocol_csv_fd=0;
    initial if($value$plusargs("mic_protocol_csv=%s",protocol_csv_path)) begin
        protocol_csv_fd=$fopen(protocol_csv_path,"w");
        if(!protocol_csv_fd) $fatal(1,"Cannot open MIC protocol trace");
        $fdisplay(protocol_csv_fd,"time,settled,clock_l,address,prefetch_l,status_valid_l,cmk_status_q,adk_status,prk_status,prk_status_del,prk_are,adk_are,cak_are,cmk_are,prk_cycle,adk_cycle,cak_cycle,mad,pad,xb_select,xb_select_del,xb0_loaded,xb1_loaded,xb_clock_sel");
    end
    task record_protocol;
        input settled;
        begin
            $fdisplay(protocol_csv_fd,"%0t,%b,%b,%h,%b,%b,%b,%b,%b,%b,%b,%b,%b,%b,%b,%b,%b,%h,%h,%b,%b,%b,%b,%b",
                $time,settled,b_clk_l,cs_address,mic.prefetch_l,mic.status_valid_l,
                mic.CMK.status_valid_h,mic.ADK.status_val_h,mic.PRK.status_val_h,mic.PRK.status_val_del_h,
                mic.PRK.add_reg_ena_h,mic.ADK.add_reg_ena_h,mic.CAK.add_reg_ena_h,mic.CMK.add_reg_ena_h,
                mic.PRK.cyc_in_prog_h,mic.ADK.cyc_in_prog_h,mic.CAK.cyc_in_prog_h,
                mic.mad_h,mic.pad_h,mic.xb_select_h,mic.PRK.xb_sel_del_h,
                mic.PRK.xb0_ldd_h,mic.PRK.xb1_ldd_h,mic.clk_sel_h);
        end
    endtask
    always @(b_clk_l) if(protocol_csv_fd && mic_mode && cs_address>=14'h1814 && cs_address<=14'h1816) begin
        record_protocol(0); #1; record_protocol(1);
    end
`ifdef KA750_MEMORY
    reg [4095:0] program_trace_path;
    integer program_trace_fd=0;
    initial if($value$plusargs("program_trace=%s",program_trace_path)) begin
        program_trace_fd=$fopen(program_trace_path,"w");
        $fdisplay(program_trace_fd,"cs,ptr,addr,stack,phase,word,halt,crar,wbus,xb,ir,osr,ldir,ldosr,fetch,pc,mem,req,adr,data");
    end
    always @(posedge m_clk_l) if(program_trace_fd && rom_mode && !reset)
        $fdisplay(program_trace_fd,"%h,%h,%h,%h,%b,%h,%b,%h,%h,%h,%h,%h,%b,%b,%b,%h,%d,%b,%h,%h",cs_address,
            dpm.msid_instance.MSQ.ustkptr_h,dpm.msid_instance.ustk_addr_h,
            dpm.msid_instance.ustk_q_h,dpm_phase1,control_word,console_halt_l,console.crar,resolved_wbus,mic_xbuf,
            dpm.msid_instance.instrdec_instance.ir_h,dpm.msid_instance.instrdec_instance.gate_array.osr,
            dpm.msid_instance.ld_ir_l,dpm_osr,dpm_fetch,
            {mic.ADP.ADD3.pc_q_h,mic.ADP.ADD2.pc_q_h,mic.ADP.ADD1.pc_q_h,mic.ADP.ADD0.pc_q_h},
            main_ram.transactions,mem_request,mem_address,mem_rdata);
`endif
    integer rc, operation, arg_address, arg_data;
    integer b_edges=0, m_edges=0;
    always @(negedge m_clk_l) m_edges=m_edges+1;
    always @(negedge b_clk_l) b_edges=b_edges+1;
    integer executed_count=0;
    reg [13:0] executed_address[0:32767];
    reg [79:0] executed_word[0:32767];
    always @(posedge m_clk_l or posedge reset) begin
        if(reset) executed_count<=0;
        else if(literal_mode && (rom_mode || cs_address[13:6]==8'h60)) begin
            if(executed_count >= (rom_mode ? 32768 : 256)) $fatal(1,"Microinstruction budget exhausted");
            executed_address[executed_count]<=cs_address;
            executed_word[executed_count]<=control_word;
            executed_count<=executed_count+1;
        end
    end
    // Observe actual DPM decode/data at the same edge as RDM WBUS capture.
    // Keep observations unknown until a real capture occurs.
    integer opcode_capture_count=0;
    reg [9:0] captured_alpctl, captured_alp_opcode;
    reg [31:0] captured_rbus_l, captured_wbus;
    reg [3:0] captured_rspa, captured_bank_selects;
    always @(negedge m_clk_l or posedge reset) begin
        if(reset) opcode_capture_count<=0;
        else if(literal_mode && !execution.active_cf[4]) begin
            opcode_capture_count<=opcode_capture_count+1;
            captured_alpctl<=dpm.alpctl_h;
            captured_alp_opcode<=dpm.alps.alp_opc_h;
            captured_rbus_l<=dpm.rbus_l;
            captured_wbus<=dpm_wbus;
            captured_rspa<=dpm.rspa_h;
            captured_bank_selects<={dpm.rcs_tmp_l,dpm.rcs_gpr_l,dpm.rcs_ipr_l,dpm.mcs_tmp_l};
        end
    end
    // Observe physical RTMP0 SRAM slices and actual write-pin activity.
    wire [31:0] rtmp0 = {dpm.spad_r.tmp_24_h.stor[0],dpm.spad_r.tmp_24_l.stor[0],
        dpm.spad_r.tmp_16_h.stor[0],dpm.spad_r.tmp_16_l.stor[0],
        dpm.spad_r.tmp_8_h.stor[0],dpm.spad_r.tmp_8_l.stor[0],
        dpm.spad_r.tmp_0_h.stor[0],dpm.spad_r.tmp_0_l.stor[0]};
    integer scratch_writes=0;
    reg [3:0] scratch_write_address, scratch_write_enables;
    reg [31:0] scratch_write_data;
    always @(negedge dpm._ram_spw_l[0] or posedge reset) begin
        if(reset) scratch_writes<=0;
        else if(literal_mode && !dpm.rcs_tmp_l) begin
            scratch_writes<=scratch_writes+1;
            scratch_write_address<=dpm.rspa_h;
            scratch_write_enables<=dpm._ram_spw_l;
            scratch_write_data<=dpm.wbus_h;
        end
    end
    wire [31:0] ipr0 = {dpm.spad_r.ipr_24_h.stor[0], dpm.spad_r.ipr_24_l.stor[0], dpm.spad_r.ipr_16_h.stor[0], dpm.spad_r.ipr_16_l.stor[0], dpm.spad_r.ipr_8_h.stor[0], dpm.spad_r.ipr_8_l.stor[0], dpm.spad_r.ipr_0_h.stor[0], dpm.spad_r.ipr_0_l.stor[0]};
    wire [31:0] gpr0 = {dpm.spad_r.gpr_24_h.stor[0], dpm.spad_r.gpr_24_l.stor[0], dpm.spad_r.gpr_16_h.stor[0], dpm.spad_r.gpr_16_l.stor[0], dpm.spad_r.gpr_8_h.stor[0], dpm.spad_r.gpr_8_l.stor[0], dpm.spad_r.gpr_0_h.stor[0], dpm.spad_r.gpr_0_l.stor[0]};
    wire [31:0] mtmp0 = {dpm.spad_m.mtmp_ram_24_h.stor[0], dpm.spad_m.mtmp_ram_24_l.stor[0], dpm.spad_m.mtmp_ram_16_h.stor[0], dpm.spad_m.mtmp_ram_16_l.stor[0], dpm.spad_m.mtmp_ram_8_h.stor[0], dpm.spad_m.mtmp_ram_8_l.stor[0], dpm.spad_m.mtmp_ram_0_h.stor[0], dpm.spad_m.mtmp_ram_0_l.stor[0]};
    integer ipr_writes=0, gpr_writes=0, mtmp_writes=0;
    reg [3:0] ipr_write_address, ipr_write_enables, ipr_write_selects;
    reg [31:0] ipr_write_data;
    always @(negedge dpm._ram_spw_l[0] or posedge reset) begin
        if(reset) begin ipr_writes<=0;gpr_writes<=0;mtmp_writes<=0;end
        else if(literal_mode) begin
            if(!dpm.rcs_ipr_l) begin
                ipr_writes<=ipr_writes+1;
                ipr_write_address<=dpm.rspa_h;
                ipr_write_enables<=dpm._ram_spw_l;
                ipr_write_selects<={dpm.rcs_tmp_l,dpm.rcs_gpr_l,dpm.rcs_ipr_l,dpm.mcs_tmp_l};
                ipr_write_data<=dpm.wbus_h;
            end
            if(!dpm.rcs_gpr_l) gpr_writes<=gpr_writes+1;
            if(!dpm.mcs_tmp_l) mtmp_writes<=mtmp_writes+1;
        end
    end
    wire [31:0] q_register = {dpm.alps.alps.alp_6h.alp.dp.qreg_h, dpm.alps.alps.alp_6l.alp.dp.qreg_h, dpm.alps.alps.alp_4h.alp.dp.qreg_h, dpm.alps.alps.alp_4l.alp.dp.qreg_h, dpm.alps.alps.alp_2h.alp.dp.qreg_h, dpm.alps.alps.alp_2l.alp.dp.qreg_h, dpm.alps.alps.alp_0h.alp.dp.qreg_h, dpm.alps.alps.alp_0l.alp.dp.qreg_h};
    reg [31:0] captured_q;
    always @(negedge m_clk_l)
        if(literal_mode && !execution.active_cf[4]) captured_q<=q_register;
    wire [31:0] d_storage_l = {dpm.alps.alps.alp_6h.alp.dp.dreg_l, dpm.alps.alps.alp_6l.alp.dp.dreg_l, dpm.alps.alps.alp_4h.alp.dp.dreg_l, dpm.alps.alps.alp_4l.alp.dp.dreg_l, dpm.alps.alps.alp_2h.alp.dp.dreg_l, dpm.alps.alps.alp_2l.alp.dp.dreg_l, dpm.alps.alps.alp_0h.alp.dp.dreg_l, dpm.alps.alps.alp_0l.alp.dp.dreg_l};
    reg [31:0] captured_d_storage_l;
    always @(negedge m_clk_l)
        if(literal_mode && !execution.active_cf[4]) captured_d_storage_l<=d_storage_l;
    task tick; begin #5;host_clk=1;#5;host_clk=0;#5;end endtask
    task settle; begin #2000;end endtask
    initial begin
        $display("READY");$fflush();
        forever begin
            rc=$fscanf(32'h80000000,"%d %h %h",operation,arg_address,arg_data);
            if(rc!=3) $fatal(1,"Invalid clock bridge input or EOF");
            address=arg_address;write_data=arg_data;#5;
            case(operation)
                0: begin $display("BYE");$fflush();$finish;end
                1: begin
                    if(write_valid!==1) $fatal(1,"Unsupported clock write %h",address);
                    write=1;tick;write=0;settle;
                    $display("OK");
                end
                2: begin
                    if(exec_read_valid) begin
                        $display("DATA %02h",exec_read_data);
                    end else if(address==16'hf820 && cstore_mode) begin
                        $display("DATA %02h",{2'b0,front_parity,5'b0});
                    end else begin
                    if(read_valid!==1) $fatal(1,"Unsupported clock read %h",address);
                    // X in unrelated visibility bits may not hide a bad clock.
                    if(b_clk_l!==0 && b_clk_l!==1) $fatal(1,"Unknown DPM B CLOCK");
                    if(address==16'hf825) $display("BITS %08b",read_data);
                    else $display("DATA %02h",read_data);
                    end
                end
                3: begin
                    init_fixture=1;reset=1;tick;settle;
                    reset=0;settle;init_fixture=0;settle;
                    $display("OK");
                end
                4: begin fault=arg_address;settle;$display("OK");end
                6: begin
                    $display("CLOCK %0d %b %b %b %b",b_edges,b_clk_l,
                        mseq_init_l,disable_hi_next_h,clock_stopped);
                end
                7: begin
                    $display("STEP %0d %0d %b %b %h %h",b_edges,m_edges,
                        b_clk_l,m_clk_l,cs_address,rdm.cs_trap);
                end
                8: begin cstore_mode=1;$display("OK");end
                9: begin
                    // Fault bit index and polarity; faults affect physical bus
                    // logical lines before both DPM and external parity latches.
                    if(arg_address>=80) $fatal(1,"Invalid CS fault index");
                    if(arg_data==0) stuck_low[arg_address]=1;
                    else stuck_high[arg_address]=1;
                    $display("OK");
                end
                10: $display("CS %020h %b %b %b %b",control_word,cs_par_error,
                    front_parity,ubi_busf_par,hnext_par);
                11: begin
                    if(arg_address>=80 || arg_data>=80) $fatal(1,"Invalid tied CS bit");
                    tie_enable=1;tie_a=arg_address;tie_b=arg_data;$display("OK");
                end
                12: $display("STORE %02h %020h",control_file,physical_word);
                37: begin
`ifdef KA750_ROM
                    rom_mode=1;literal_mode=1;cstore_mode=1;mic_mode=1;$display("OK");
`else
                    $fatal(1,"ROM support not compiled");
`endif
                end
`ifdef KA750_CONSOLE
                40: begin
                    if(console_rx_valid) $fatal(1,"Console receive overrun");
                    console_rx_data=arg_data;console_rx_valid=1;$display("OK");
                end
                41: begin
                    if(console_output_read<console_output_count) begin
                        $display("CHAR %02h",console_output[console_output_read]);
                        console_output_read=console_output_read+1;
                    end else $display("EMPTY");
                end
`ifdef KA750_MEMORY
                43: $display("MEM %06h %0d",ram_bytes,main_ram.transactions);
                45: $display("CPU cs=%h phase=%b stall=%b utrap=%b flags=%b%b%b%b%b%b%b%b are=%b cyc=%b sv=%b pc=%h",cs_address,dpm_phase1,mic_stall,mic_utrap_l,
                    mic.PRK.delay_stall_h,mic.PRK.bus_cyc_stall_h,mic.PRK.xb_stall_h,
                    mic.PRK.pa_bus_ph1_stall_h,mic.PRK.pa_bus_ph2_stall_h,mic.PRK.msrc_stall_h,
                    mic.PRK.mdr_stall_h,mic.PRK.mem_cyc_stall_h,
                    mic.PRK.add_reg_ena_h,mic.PRK.cyc_in_prog_h,mic.PRK.status_val_h,
                    {mic.ADP.ADD3.pc_q_h,mic.ADP.ADD2.pc_q_h,mic.ADP.ADD1.pc_q_h,mic.ADP.ADD0.pc_q_h});
                44: begin ram_bytes=arg_address;$display("OK");end
`endif
                42: $display("CON %04h %02h %b %b",cs_address,console.wctrl,console_rx_valid,console_halt_l);
`endif
                38: begin
                    if(arg_address<1 || arg_address>1000000) $fatal(1,"Invalid oscillator wait budget");
                    repeat(arg_address) @(posedge reference_osc);
                    $display("OK");
                end
                35: begin
                    invalid_tb_tags=0; invalid_cache_tags=0;
                    for(scan_index=0;scan_index<256;scan_index=scan_index+1) begin
                        if((^{mic.TLB.GRP0.TAG.TTAG0.memory[scan_index],mic.TLB.GRP0.TAG.TTAG1.memory[scan_index],mic.TLB.GRP0.TAG.TTAG2.memory[scan_index],mic.TLB.GRP0.TAG.TTAG3.memory[scan_index],mic.TLB.GRP0.TAG.TPAR.memory[scan_index]}) !== 1'bx &&
                           mic.TLB.GRP0.TAG.TTAG3.memory[scan_index][3] === 1'b0) invalid_tb_tags=invalid_tb_tags+1;
                        if((^{mic.TLB.GRP1.TAG.TTAG0.memory[scan_index],mic.TLB.GRP1.TAG.TTAG1.memory[scan_index],mic.TLB.GRP1.TAG.TTAG2.memory[scan_index],mic.TLB.GRP1.TAG.TTAG3.memory[scan_index],mic.TLB.GRP1.TAG.TPAR.memory[scan_index]}) !== 1'bx &&
                           mic.TLB.GRP1.TAG.TTAG3.memory[scan_index][3] === 1'b0) invalid_tb_tags=invalid_tb_tags+1;
                    end
                    for(scan_index=0;scan_index<1024;scan_index=scan_index+1)
                        if(mic.CDP.TAG.CTAG12.memory[scan_index] === 1'b0) invalid_cache_tags=invalid_cache_tags+1;
                    $display("MIC %0d %0d %0d %0d %0d %0d %0d %0d",invalid_tb_tags,invalid_cache_tags,
                        mic_prefetches,mic_xb0_loads,mic_xb1_loads,mic_stalls,mic_proc_inits,mic_cmi_cycles);
                end
                34: begin
                    // Negative runs only: faults in the actual incrementer,
                    // cache write-data register, or instruction buffer storage.
                    case(arg_address)
                        1: force mic.ADP.ADD0.inc_q_h[2]=1'b0;
                        2: force mic.MDP.MDR1.wdr_h[0]=1'b0;
                        3: force mic.MDP.MDR0.xb0_h[0]=1'b1;
                        4: force mic.ADP.ADD0.pc_q_h[2]=1'b0;
                        default: $fatal(1,"Invalid MIC fault");
                    endcase
                    $display("OK");
                end
                32: begin
                    // Prime the isolated board from the already fetched DPM
                    // word, then connect its real stall/trap/bus outputs.
                    if(!mic_mode) begin mic_start_reset=1; #1; mic_start_reset=0; #1; end
                    mic_mode=1; $display("OK");
                end
                13: begin literal_mode=1;cstore_mode=1;$display("OK");end
                14: $display("LITERAL %h %h %h %h %h %h %02h %b",cs_address,
                    dpm._lonlit_l,dpm.rbus_l,dpm_wbus,holding,rdm.cs_trap,
                    execution.active_cf,clock_stopped);
                15: begin
                    if(arg_address>=32) $fatal(1,"Invalid WBUS fault bit");
                    if(arg_data==0) wbus_stuck_low[arg_address]=1;
                    else wbus_stuck_high[arg_address]=1;
                    $display("OK");
                end
                16: begin
                    if(arg_address==32768) $display("EXEC_COUNT %0d",executed_count);
                    else if(arg_address>=0 && arg_address<executed_count)
                        $display("MICRO %04h %020h",executed_address[arg_address],executed_word[arg_address]);
                    else $fatal(1,"Invalid microinstruction trace index");
                end
                17: begin
                    if(arg_address>=32) $fatal(1,"Invalid literal-register fault bit");
                    if(arg_data==0) literal_stuck_low[arg_address]=1;
                    else literal_stuck_high[arg_address]=1;
                    $display("OK");
                end
                18: begin
                    if(arg_address==0) force dpm.litreg_clk_h=1'b0;
                    else force dpm._litr_rbus_l=32'hffffffff;
                    $display("OK");
                end
                19: $display("DECODE %0d %03h %03h %08h %08h",opcode_capture_count,
                    captured_alpctl,captured_alp_opcode,captured_rbus_l,captured_wbus);
                20: $display("SCRATCH %08h %08h %08h %0d %h %h %08h",rtmp0,wd_data,holding,
                    scratch_writes,scratch_write_address,scratch_write_enables,scratch_write_data);
                21: begin
                    if(arg_address>=32) $fatal(1,"Invalid WD drive fault bit");
                    if(arg_data==0) wd_stuck_low[arg_address]=1;
                    else wd_stuck_high[arg_address]=1;
                    $display("OK");
                end
                22: begin
                    if(arg_address==0) force dpm._ram_spw_l=4'hf;
                    else force dpm._spad_rbus_l=32'hffffffff;
                    $display("OK");
                end
                23: $display("IPR %08h %08h %08h %08h %0d %0d %0d %0d %h %h %h %08h %h %h",
                    ipr0,rtmp0,gpr0,mtmp0,ipr_writes,scratch_writes,gpr_writes,mtmp_writes,
                    ipr_write_address,ipr_write_enables,ipr_write_selects,ipr_write_data,
                    captured_rspa,captured_bank_selects);
                24: begin
                    if(arg_address==0) force dpm.rcs_ipr_l=1'b1;
                    else force dpm.rcs_gpr_l=1'b0;
                    $display("OK");
                end
                25: $display("QREGISTER %08h",captured_q);
                26: begin
                    if(arg_address==0) begin
                        force dpm.alps.alps.alp_0l.alp.qreg_en_h=1'b0;
                        force dpm.alps.alps.alp_0h.alp.qreg_en_h=1'b0;
                        force dpm.alps.alps.alp_2l.alp.qreg_en_h=1'b0;
                        force dpm.alps.alps.alp_2h.alp.qreg_en_h=1'b0;
                        force dpm.alps.alps.alp_4l.alp.qreg_en_h=1'b0;
                        force dpm.alps.alps.alp_4h.alp.qreg_en_h=1'b0;
                        force dpm.alps.alps.alp_6l.alp.qreg_en_h=1'b0;
                        force dpm.alps.alps.alp_6h.alp.qreg_en_h=1'b0;
                    end
                    else begin
                        force dpm.alps.alps.alp_0l.wmux_oe_h=1'b0;
                        force dpm.alps.alps.alp_0h.wmux_oe_h=1'b0;
                        force dpm.alps.alps.alp_2l.wmux_oe_h=1'b0;
                        force dpm.alps.alps.alp_2h.wmux_oe_h=1'b0;
                        force dpm.alps.alps.alp_4l.wmux_oe_h=1'b0;
                        force dpm.alps.alps.alp_4h.wmux_oe_h=1'b0;
                        force dpm.alps.alps.alp_6l.wmux_oe_h=1'b0;
                        force dpm.alps.alps.alp_6h.wmux_oe_h=1'b0;
                    end
                    $display("OK");
                end
                27: begin
                    case(arg_address)
                        0: if(arg_data==0) force dpm.alps.alps.alp_0l.alp.dp.qreg_h[0]=1'b0;
                            else force dpm.alps.alps.alp_0l.alp.dp.qreg_h[0]=1'b1;
                        1: if(arg_data==0) force dpm.alps.alps.alp_0l.alp.dp.qreg_h[1]=1'b0;
                            else force dpm.alps.alps.alp_0l.alp.dp.qreg_h[1]=1'b1;
                        2: if(arg_data==0) force dpm.alps.alps.alp_0l.alp.dp.qreg_h[2]=1'b0;
                            else force dpm.alps.alps.alp_0l.alp.dp.qreg_h[2]=1'b1;
                        3: if(arg_data==0) force dpm.alps.alps.alp_0l.alp.dp.qreg_h[3]=1'b0;
                            else force dpm.alps.alps.alp_0l.alp.dp.qreg_h[3]=1'b1;
                        4: if(arg_data==0) force dpm.alps.alps.alp_0h.alp.dp.qreg_h[0]=1'b0;
                            else force dpm.alps.alps.alp_0h.alp.dp.qreg_h[0]=1'b1;
                        5: if(arg_data==0) force dpm.alps.alps.alp_0h.alp.dp.qreg_h[1]=1'b0;
                            else force dpm.alps.alps.alp_0h.alp.dp.qreg_h[1]=1'b1;
                        6: if(arg_data==0) force dpm.alps.alps.alp_0h.alp.dp.qreg_h[2]=1'b0;
                            else force dpm.alps.alps.alp_0h.alp.dp.qreg_h[2]=1'b1;
                        7: if(arg_data==0) force dpm.alps.alps.alp_0h.alp.dp.qreg_h[3]=1'b0;
                            else force dpm.alps.alps.alp_0h.alp.dp.qreg_h[3]=1'b1;
                        8: if(arg_data==0) force dpm.alps.alps.alp_2l.alp.dp.qreg_h[0]=1'b0;
                            else force dpm.alps.alps.alp_2l.alp.dp.qreg_h[0]=1'b1;
                        9: if(arg_data==0) force dpm.alps.alps.alp_2l.alp.dp.qreg_h[1]=1'b0;
                            else force dpm.alps.alps.alp_2l.alp.dp.qreg_h[1]=1'b1;
                        10: if(arg_data==0) force dpm.alps.alps.alp_2l.alp.dp.qreg_h[2]=1'b0;
                            else force dpm.alps.alps.alp_2l.alp.dp.qreg_h[2]=1'b1;
                        11: if(arg_data==0) force dpm.alps.alps.alp_2l.alp.dp.qreg_h[3]=1'b0;
                            else force dpm.alps.alps.alp_2l.alp.dp.qreg_h[3]=1'b1;
                        12: if(arg_data==0) force dpm.alps.alps.alp_2h.alp.dp.qreg_h[0]=1'b0;
                            else force dpm.alps.alps.alp_2h.alp.dp.qreg_h[0]=1'b1;
                        13: if(arg_data==0) force dpm.alps.alps.alp_2h.alp.dp.qreg_h[1]=1'b0;
                            else force dpm.alps.alps.alp_2h.alp.dp.qreg_h[1]=1'b1;
                        14: if(arg_data==0) force dpm.alps.alps.alp_2h.alp.dp.qreg_h[2]=1'b0;
                            else force dpm.alps.alps.alp_2h.alp.dp.qreg_h[2]=1'b1;
                        15: if(arg_data==0) force dpm.alps.alps.alp_2h.alp.dp.qreg_h[3]=1'b0;
                            else force dpm.alps.alps.alp_2h.alp.dp.qreg_h[3]=1'b1;
                        16: if(arg_data==0) force dpm.alps.alps.alp_4l.alp.dp.qreg_h[0]=1'b0;
                            else force dpm.alps.alps.alp_4l.alp.dp.qreg_h[0]=1'b1;
                        17: if(arg_data==0) force dpm.alps.alps.alp_4l.alp.dp.qreg_h[1]=1'b0;
                            else force dpm.alps.alps.alp_4l.alp.dp.qreg_h[1]=1'b1;
                        18: if(arg_data==0) force dpm.alps.alps.alp_4l.alp.dp.qreg_h[2]=1'b0;
                            else force dpm.alps.alps.alp_4l.alp.dp.qreg_h[2]=1'b1;
                        19: if(arg_data==0) force dpm.alps.alps.alp_4l.alp.dp.qreg_h[3]=1'b0;
                            else force dpm.alps.alps.alp_4l.alp.dp.qreg_h[3]=1'b1;
                        20: if(arg_data==0) force dpm.alps.alps.alp_4h.alp.dp.qreg_h[0]=1'b0;
                            else force dpm.alps.alps.alp_4h.alp.dp.qreg_h[0]=1'b1;
                        21: if(arg_data==0) force dpm.alps.alps.alp_4h.alp.dp.qreg_h[1]=1'b0;
                            else force dpm.alps.alps.alp_4h.alp.dp.qreg_h[1]=1'b1;
                        22: if(arg_data==0) force dpm.alps.alps.alp_4h.alp.dp.qreg_h[2]=1'b0;
                            else force dpm.alps.alps.alp_4h.alp.dp.qreg_h[2]=1'b1;
                        23: if(arg_data==0) force dpm.alps.alps.alp_4h.alp.dp.qreg_h[3]=1'b0;
                            else force dpm.alps.alps.alp_4h.alp.dp.qreg_h[3]=1'b1;
                        24: if(arg_data==0) force dpm.alps.alps.alp_6l.alp.dp.qreg_h[0]=1'b0;
                            else force dpm.alps.alps.alp_6l.alp.dp.qreg_h[0]=1'b1;
                        25: if(arg_data==0) force dpm.alps.alps.alp_6l.alp.dp.qreg_h[1]=1'b0;
                            else force dpm.alps.alps.alp_6l.alp.dp.qreg_h[1]=1'b1;
                        26: if(arg_data==0) force dpm.alps.alps.alp_6l.alp.dp.qreg_h[2]=1'b0;
                            else force dpm.alps.alps.alp_6l.alp.dp.qreg_h[2]=1'b1;
                        27: if(arg_data==0) force dpm.alps.alps.alp_6l.alp.dp.qreg_h[3]=1'b0;
                            else force dpm.alps.alps.alp_6l.alp.dp.qreg_h[3]=1'b1;
                        28: if(arg_data==0) force dpm.alps.alps.alp_6h.alp.dp.qreg_h[0]=1'b0;
                            else force dpm.alps.alps.alp_6h.alp.dp.qreg_h[0]=1'b1;
                        29: if(arg_data==0) force dpm.alps.alps.alp_6h.alp.dp.qreg_h[1]=1'b0;
                            else force dpm.alps.alps.alp_6h.alp.dp.qreg_h[1]=1'b1;
                        30: if(arg_data==0) force dpm.alps.alps.alp_6h.alp.dp.qreg_h[2]=1'b0;
                            else force dpm.alps.alps.alp_6h.alp.dp.qreg_h[2]=1'b1;
                        31: if(arg_data==0) force dpm.alps.alps.alp_6h.alp.dp.qreg_h[3]=1'b0;
                            else force dpm.alps.alps.alp_6h.alp.dp.qreg_h[3]=1'b1;
                        default: $fatal(1,"Invalid Q-register fault bit");
                    endcase
                    $display("OK");
                end
                28: $display("DREGISTER %08h %08h",~captured_d_storage_l,captured_d_storage_l);
                29: begin
                    if(arg_address==0) begin
                        force dpm.alps.alps.alp_0l.alp.dreg_en_h=1'b0;
                        force dpm.alps.alps.alp_0h.alp.dreg_en_h=1'b0;
                        force dpm.alps.alps.alp_2l.alp.dreg_en_h=1'b0;
                        force dpm.alps.alps.alp_2h.alp.dreg_en_h=1'b0;
                        force dpm.alps.alps.alp_4l.alp.dreg_en_h=1'b0;
                        force dpm.alps.alps.alp_4h.alp.dreg_en_h=1'b0;
                        force dpm.alps.alps.alp_6l.alp.dreg_en_h=1'b0;
                        force dpm.alps.alps.alp_6h.alp.dreg_en_h=1'b0;
                    end else begin
                        force dpm.alps.alps.alp_0l.alp.dp.amux_h=4'h0;
                        force dpm.alps.alps.alp_0h.alp.dp.amux_h=4'h0;
                        force dpm.alps.alps.alp_2l.alp.dp.amux_h=4'h0;
                        force dpm.alps.alps.alp_2h.alp.dp.amux_h=4'h0;
                        force dpm.alps.alps.alp_4l.alp.dp.amux_h=4'h0;
                        force dpm.alps.alps.alp_4h.alp.dp.amux_h=4'h0;
                        force dpm.alps.alps.alp_6l.alp.dp.amux_h=4'h0;
                        force dpm.alps.alps.alp_6h.alp.dp.amux_h=4'h0;
                    end
                    $display("OK");
                end
                30: begin
                    case(arg_address)
                        0: if(arg_data==0) force dpm.alps.alps.alp_0l.alp.dp.dreg_l[0]=1'b0;
                            else force dpm.alps.alps.alp_0l.alp.dp.dreg_l[0]=1'b1;
                        1: if(arg_data==0) force dpm.alps.alps.alp_0l.alp.dp.dreg_l[1]=1'b0;
                            else force dpm.alps.alps.alp_0l.alp.dp.dreg_l[1]=1'b1;
                        2: if(arg_data==0) force dpm.alps.alps.alp_0l.alp.dp.dreg_l[2]=1'b0;
                            else force dpm.alps.alps.alp_0l.alp.dp.dreg_l[2]=1'b1;
                        3: if(arg_data==0) force dpm.alps.alps.alp_0l.alp.dp.dreg_l[3]=1'b0;
                            else force dpm.alps.alps.alp_0l.alp.dp.dreg_l[3]=1'b1;
                        4: if(arg_data==0) force dpm.alps.alps.alp_0h.alp.dp.dreg_l[0]=1'b0;
                            else force dpm.alps.alps.alp_0h.alp.dp.dreg_l[0]=1'b1;
                        5: if(arg_data==0) force dpm.alps.alps.alp_0h.alp.dp.dreg_l[1]=1'b0;
                            else force dpm.alps.alps.alp_0h.alp.dp.dreg_l[1]=1'b1;
                        6: if(arg_data==0) force dpm.alps.alps.alp_0h.alp.dp.dreg_l[2]=1'b0;
                            else force dpm.alps.alps.alp_0h.alp.dp.dreg_l[2]=1'b1;
                        7: if(arg_data==0) force dpm.alps.alps.alp_0h.alp.dp.dreg_l[3]=1'b0;
                            else force dpm.alps.alps.alp_0h.alp.dp.dreg_l[3]=1'b1;
                        8: if(arg_data==0) force dpm.alps.alps.alp_2l.alp.dp.dreg_l[0]=1'b0;
                            else force dpm.alps.alps.alp_2l.alp.dp.dreg_l[0]=1'b1;
                        9: if(arg_data==0) force dpm.alps.alps.alp_2l.alp.dp.dreg_l[1]=1'b0;
                            else force dpm.alps.alps.alp_2l.alp.dp.dreg_l[1]=1'b1;
                        10: if(arg_data==0) force dpm.alps.alps.alp_2l.alp.dp.dreg_l[2]=1'b0;
                            else force dpm.alps.alps.alp_2l.alp.dp.dreg_l[2]=1'b1;
                        11: if(arg_data==0) force dpm.alps.alps.alp_2l.alp.dp.dreg_l[3]=1'b0;
                            else force dpm.alps.alps.alp_2l.alp.dp.dreg_l[3]=1'b1;
                        12: if(arg_data==0) force dpm.alps.alps.alp_2h.alp.dp.dreg_l[0]=1'b0;
                            else force dpm.alps.alps.alp_2h.alp.dp.dreg_l[0]=1'b1;
                        13: if(arg_data==0) force dpm.alps.alps.alp_2h.alp.dp.dreg_l[1]=1'b0;
                            else force dpm.alps.alps.alp_2h.alp.dp.dreg_l[1]=1'b1;
                        14: if(arg_data==0) force dpm.alps.alps.alp_2h.alp.dp.dreg_l[2]=1'b0;
                            else force dpm.alps.alps.alp_2h.alp.dp.dreg_l[2]=1'b1;
                        15: if(arg_data==0) force dpm.alps.alps.alp_2h.alp.dp.dreg_l[3]=1'b0;
                            else force dpm.alps.alps.alp_2h.alp.dp.dreg_l[3]=1'b1;
                        16: if(arg_data==0) force dpm.alps.alps.alp_4l.alp.dp.dreg_l[0]=1'b0;
                            else force dpm.alps.alps.alp_4l.alp.dp.dreg_l[0]=1'b1;
                        17: if(arg_data==0) force dpm.alps.alps.alp_4l.alp.dp.dreg_l[1]=1'b0;
                            else force dpm.alps.alps.alp_4l.alp.dp.dreg_l[1]=1'b1;
                        18: if(arg_data==0) force dpm.alps.alps.alp_4l.alp.dp.dreg_l[2]=1'b0;
                            else force dpm.alps.alps.alp_4l.alp.dp.dreg_l[2]=1'b1;
                        19: if(arg_data==0) force dpm.alps.alps.alp_4l.alp.dp.dreg_l[3]=1'b0;
                            else force dpm.alps.alps.alp_4l.alp.dp.dreg_l[3]=1'b1;
                        20: if(arg_data==0) force dpm.alps.alps.alp_4h.alp.dp.dreg_l[0]=1'b0;
                            else force dpm.alps.alps.alp_4h.alp.dp.dreg_l[0]=1'b1;
                        21: if(arg_data==0) force dpm.alps.alps.alp_4h.alp.dp.dreg_l[1]=1'b0;
                            else force dpm.alps.alps.alp_4h.alp.dp.dreg_l[1]=1'b1;
                        22: if(arg_data==0) force dpm.alps.alps.alp_4h.alp.dp.dreg_l[2]=1'b0;
                            else force dpm.alps.alps.alp_4h.alp.dp.dreg_l[2]=1'b1;
                        23: if(arg_data==0) force dpm.alps.alps.alp_4h.alp.dp.dreg_l[3]=1'b0;
                            else force dpm.alps.alps.alp_4h.alp.dp.dreg_l[3]=1'b1;
                        24: if(arg_data==0) force dpm.alps.alps.alp_6l.alp.dp.dreg_l[0]=1'b0;
                            else force dpm.alps.alps.alp_6l.alp.dp.dreg_l[0]=1'b1;
                        25: if(arg_data==0) force dpm.alps.alps.alp_6l.alp.dp.dreg_l[1]=1'b0;
                            else force dpm.alps.alps.alp_6l.alp.dp.dreg_l[1]=1'b1;
                        26: if(arg_data==0) force dpm.alps.alps.alp_6l.alp.dp.dreg_l[2]=1'b0;
                            else force dpm.alps.alps.alp_6l.alp.dp.dreg_l[2]=1'b1;
                        27: if(arg_data==0) force dpm.alps.alps.alp_6l.alp.dp.dreg_l[3]=1'b0;
                            else force dpm.alps.alps.alp_6l.alp.dp.dreg_l[3]=1'b1;
                        28: if(arg_data==0) force dpm.alps.alps.alp_6h.alp.dp.dreg_l[0]=1'b0;
                            else force dpm.alps.alps.alp_6h.alp.dp.dreg_l[0]=1'b1;
                        29: if(arg_data==0) force dpm.alps.alps.alp_6h.alp.dp.dreg_l[1]=1'b0;
                            else force dpm.alps.alps.alp_6h.alp.dp.dreg_l[1]=1'b1;
                        30: if(arg_data==0) force dpm.alps.alps.alp_6h.alp.dp.dreg_l[2]=1'b0;
                            else force dpm.alps.alps.alp_6h.alp.dp.dreg_l[2]=1'b1;
                        31: if(arg_data==0) force dpm.alps.alps.alp_6h.alp.dp.dreg_l[3]=1'b0;
                            else force dpm.alps.alps.alp_6h.alp.dp.dreg_l[3]=1'b1;
                        default: $fatal(1,"Invalid D-register fault bit");
                    endcase
                    $display("OK");
                end
                31: begin
                    if(clock_stopped!==1) $fatal(1,"Trace clear requires stopped CPU");
                    executed_count=0;
                    $display("OK");
                end
                default: $fatal(1,"Unknown clock bridge operation");
            endcase
            $fflush();
        end
    end
endmodule
