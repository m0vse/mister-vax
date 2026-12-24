`timescale 1ns/1ps
// Individual DPM parity-path regression: no RDM, DCS RAM or monitor interpreter.
module dpm_parity_tb;
    reg cpu_osc=0;
    always #5 cpu_osc=~cpu_osc;
    wire reset=0, mseq_init_l=0, micro_addr_inh_l=1;
    wire [1:0] clk_ctrl_h=0;
    wire [13:0] cs_address=14'h3fff;
    wire [13:0] dpm_address_drive;
    reg [79:0] control_word=80'h80000000000000000000;
    reg [8:0] busf;
    reg [7:0] hnext;
    wire ubi_busf_par=~^busf, hnext_par=~^hnext;
    wire b_clk_l,m_clk_l,disable_hi_next_h,cs_par_error;
    always @(posedge m_clk_l) begin
        busf<=control_word[24:16];hnext<=control_word[13:6];
    end
    ka750_dpm dpm(.proc_init_l(!reset),
        .sac_reset_h(reset),
        .cs_addr_in_h(cs_address),
        .ubi_busf_par_h(ubi_busf_par),
        .micro_vector_h(4'b0),
        .mseq_init_l(mseq_init_l),
        .micro_addr_inh_l(micro_addr_inh_l),
        .xbuf_h(16'b0),
        .con_halt_l(1'b1),.timer_service_h(1'b0),
        .fpa_present_l(1'b1),
        .sync_aclo_h(1'b0),
        .fp_boot_h(2'b0),
        .fp_start_h(2'b0),
        .mic_latched_mbus_15_l(1'b1),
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
        .disable_hi_next_h(disable_hi_next_h),
        .cs_par_err_h(cs_par_error)
    );

    // Independent complete 40+40 logical parity groups from the micro-word
    // definition; deliberately not the DPM's nested 74S280 equations.
    wire expected = (^{control_word[78],control_word[70:34],control_word[32:31]}) |
                   ~^{control_word[79],control_word[77:71],control_word[33],control_word[30:0]};
    integer i,seed=32'h750006;
    task check; begin #2000;
        if(cs_par_error !== expected)
            $fatal(1,"DPM parity mismatch word=%020h got=%b expected=%b",control_word,cs_par_error,expected);
    end endtask
    initial begin
        check;
        for(i=0;i<80;i=i+1) begin
            control_word=80'h80000000000000000000 ^ (80'b1<<i);check;
        end
        for(i=0;i<128;i=i+1) begin
            control_word={$random(seed),$random(seed),$random(seed)};check;
        end
        $display("PASS: individual DPM parity path, valid baseline, 80 bit flips, 128 mixed words");
        $finish;
    end
    initial begin #1000000;$fatal(1,"parity module timeout");end
endmodule
