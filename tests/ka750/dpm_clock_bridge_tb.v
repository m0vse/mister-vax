`timescale 1ns/1ps
module dpm_clock_bridge_tb;
    reg reference_osc=0;
    always #5 reference_osc=~reference_osc;
    reg host_clk=0, reset=0, write=0;
    reg [15:0] address=0;
    reg [7:0] write_data=0;
    reg [3:0] fault=0;
    reg init_fixture=0;
    wire [7:0] read_data, rd_control;
    wire read_valid, write_valid, clock_stopped, dc_low;
    wire [1:0] requested_clk_ctrl;
    wire [1:0] clk_ctrl_h = fault==1 ? 2'b11 :
        fault==6 && requested_clk_ctrl==1 ? 2'b00 :
        fault==7 && requested_clk_ctrl==2 ? 2'b00 :
        fault==10 && requested_clk_ctrl==1 ? 2'b11 : requested_clk_ctrl;
    wire cpu_osc = fault==2 ? 1'b0 : reference_osc;
    // UBI DC LOW->MSEQ INIT boundary adapter, not a full UBI power sequencer.
    wire mseq_init_l = ~(init_fixture | (dc_low && fault!=3));
    wire b_clk_l, m_clk_l, disable_hi_next_h;
    wire micro_addr_inh_l;
    wire [13:0] dpm_address_drive, rdm_address_drive;
    // Comet models released open-collector CS address drivers as logic 1.
    wire [13:0] cs_address = dpm_address_drive & rdm_address_drive &
        (fault==8 ? 14'h3ffe : 14'h3fff);
    wire trace_m_clk_l = fault==9 ? 1'b1 : m_clk_l;
    // DPM21 E58/E50: DISABLE HI NEXT at scan position 1C, MSEQ INIT L at 27.
    // Other boards' visibility bits are outside this fixture and remain X.
    wire [39:0] visibility;
    assign visibility[27:0] = 28'bx;
    assign visibility[28] = fault==4 ? 1'b0 : fault==5 ? 1'bx : disable_hi_next_h;
    assign visibility[38:29] = 10'bx;
    assign visibility[39] = mseq_init_l;
    rdm_clock_registers rdm(
        .host_clk(host_clk), .reset(reset), .write(write), .address(address),
        .write_data(write_data), .read_data(read_data), .read_valid(read_valid),
        .write_valid(write_valid), .reference_osc(reference_osc), .b_clk_l(b_clk_l),
        .m_clk_l(trace_m_clk_l), .cs_address(cs_address), .vbus_parallel(visibility),
        .clk_ctrl_h(requested_clk_ctrl), .dc_low(dc_low), .rd_control(rd_control),
        .clock_stopped(clock_stopped), .micro_addr_inh_l(micro_addr_inh_l),
        .address_drive(rdm_address_drive));
    ka750_dpm dpm(
        .sac_reset_h(reset),
        .cs_addr_in_h(cs_address),
        .ubi_busf_par_h(1'b0),
        .micro_vector_h(4'b0),
        .mseq_init_l(mseq_init_l),
        .micro_addr_inh_l(micro_addr_inh_l),
        .xbuf_h(16'b0),
        .con_halt_l(1'b1),
        .fpa_present_l(1'b1),
        .sync_aclo_h(1'b0),
        .fp_boot_h(2'b0),
        .fp_start_h(2'b0),
        .mic_latched_mbus_15_l(1'b1),
        .int_pend_l(1'b1),
        .fpa_enabled_l(1'b1),
        .frnt_pnl_lock_h(1'b0),
        .prev_dest_inh_l(1'b1),
        .cs_but_h(6'b0),
        .cs_dtype_h(2'b0),
        .cs_msrc_h(5'b0),
        .cs_rsrc_h(6'b0),
        .cs_rot_h(6'b0),
        .cs_alpctl_h(10'b0),
        .cs_spw_h(2'b0),
        .cs_par_h(2'b0),
        .cs_hnext_par_h(1'b0),
        .cs_cc_h(2'b0),
        .cs_istrm_h(1'b0),
        .cs_lit_h(2'b0),
        .cs_misc_ctl_h(5'b0),
        .cs_clkx_h(1'b0),
        .cs_next_h(6'b0),
        .cs_jsr_h(1'b0),
        .cs_wctrl_h(6'b0),
        .cpu_osc_in_h(cpu_osc),
        .mic_mem_stall_h(1'b0),
        .wbus_h_in(32'hffffffff),
        .mbus_l_in(32'hffffffff),
        .msrc_xb_h(1'b0),
        .mic_utrap_l(1'b1),
        .fpa_trap_l(1'b1),
        .fpa_stall_l(1'b1),
        .clk_ctrl_h(clk_ctrl_h),
        .wcs_present_l(1'b1),
        .b_clk_l(b_clk_l),
        .m_clk_l(m_clk_l),
        .cs_addr_h(dpm_address_drive),
        .disable_hi_next_h(disable_hi_next_h)
    );
    integer rc, operation, arg_address, arg_data;
    integer b_edges=0, m_edges=0;
    always @(negedge m_clk_l) m_edges=m_edges+1;
    always @(negedge b_clk_l) b_edges=b_edges+1;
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
                    if(read_valid!==1) $fatal(1,"Unsupported clock read %h",address);
                    // X in unrelated visibility bits may not hide a bad clock.
                    if(b_clk_l!==0 && b_clk_l!==1) $fatal(1,"Unknown DPM B CLOCK");
                    $display("DATA %02h",read_data);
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
                default: $fatal(1,"Unknown clock bridge operation");
            endcase
            $fflush();
        end
    end
endmodule
