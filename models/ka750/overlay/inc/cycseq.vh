// Functional adaptation: do not issue another address-enable while the old
// completion still asserts STATUS VALID. This qualification is deliberately
// conservative; it is NOT a recovered DEC ASIC equation or timing model.
// See docs/dpm-prefetch.md and the no-guard regression.
// Reconstructed from EK-GA750-RM-001: ADK pp.28,30,32; PRK pp.275-277;
// CAK pp.79-83; CMK pp.120,126-127. No include guard: instantiated per chip.
// CHIP_* selectors are consumed and undefined here to prevent leakage.
reg prefetch_del_h = 1'b0;
reg add_reg_ena_h = 1'b0;
reg add_ena_del_h = 1'b0;
reg inval_check_h = 1'b0;
wire reset_add_ena_h;
wire replacement_h;
wire mem_req_h;
wire _seq_add_j_h;
wire _seq_inval_j_h;
wire _seq_pref_clear_h;

`ifdef CHIP_PRK
    reg prefetch_cyc_h = 1'b0;
    reg cyc_in_prog_h = 1'b0;
    reg inval_write_h = 1'b0;
    assign _seq_pref_clear_h = ~prefetch_h;
    assign reset_add_ena_h = prefetch_cyc_h | m_clk_en_h;
    assign replacement_h = status_val_h & ~add_ena_del_h & read_h;
    assign mem_req_h = prefetch_del_h |
        (bus_cyc_dec_h & prefetch_l & ~replacement_h);
    assign _seq_add_j_h = mem_req_h & ~inval_check_h & ~cyc_in_prog_h & status_valid_l;
    assign _seq_inval_j_h = ~mmux_sel_s1_h & ~snapshot_cmi_l &
        (~mem_req_h | (~add_reg_ena_h & cyc_in_prog_h) |
         (add_reg_ena_h & reset_add_ena_h));
    `FF_PRESET_P(b_clk_l, prefetch_del_h, prefetch_del_h, prefetch_cyc_h)
    `RSFF(add_reg_ena_h, status_val_h, cyc_in_prog_h)
    `FF_RESET_P(b_clk_l, ~inval_check_h, inval_check_h, inval_write_h)
    `FF_PRESET_P(b_clk_l, add_reg_ena_h, add_reg_ena_h, add_ena_del_h)
    `undef CHIP_PRK
`elsif CHIP_CMK
    wire prefetch_h = ~prefetch_l;
    reg prefetch_cycle_h = 1'b0;
    reg inval_write_h = 1'b0;
    assign _seq_pref_clear_h = ~prefetch_h;
    assign reset_add_ena_h = prefetch_cycle_h | m_clk_en_h;
    assign replacement_h = status_valid_h & ~add_ena_del_h & read_h;
    assign mem_req_h = (prefetch_del_h |
        (bus_cyc_dec_h & prefetch_l & ~replacement_h)) & ~busy_h & ~cmi_in_prog_h;
    assign _seq_add_j_h = mem_req_h & ~inval_check_h & status_valid_l;
    assign _seq_inval_j_h = ~mmux_sel_s1_h & snapshot_cmi_h &
        (~mem_req_h | (add_reg_ena_h & reset_add_ena_h));
    // CMK p.120: this is a transparent latch, not the ADK/CAK/PRK FF.
    `LATCH_P(add_reg_ena_h, prefetch_h, prefetch_cycle_h)
    `FF_P(b_clk_l, add_reg_ena_h, add_ena_del_h)
    `FF_RESET_P(b_clk_l, ~inval_check_h, inval_check_h, inval_write_h)
    `undef CHIP_CMK
`else
    reg prefetch_cyc_h = 1'b0;
    reg cyc_in_prog_h = 1'b0;
    `FF_PRESET_P(b_clk_l, add_reg_ena_h, add_reg_ena_h, add_ena_del_h)
    assign reset_add_ena_h = prefetch_cyc_h | m_clk_en_h;
    assign replacement_h = status_val_h & ~add_ena_del_h & read_h;
    assign mem_req_h = (prefetch_del_h |
        (bus_cyc_dec_h & prefetch_l & ~replacement_h)) &
        (add_reg_ena_h | ~cyc_in_prog_h);
    assign _seq_add_j_h = mem_req_h & ~inval_check_h & status_valid_l;
    `FF_PRESET_P(b_clk_l, prefetch_del_h, prefetch_del_h, prefetch_cyc_h)
    `ifdef CHIP_CAK
        reg inval_write_h = 1'b0;
        assign _seq_pref_clear_h = ~prefetch_h;
        assign _seq_inval_j_h = ~mmux_sel_s1_h & ~snapshot_cmi_l &
            (~mem_req_h | (add_reg_ena_h & reset_add_ena_h));
        wire _seq_cyc_reset_h = status_val_h | proc_init_h;
        `RSFF(add_reg_ena_h, _seq_cyc_reset_h, cyc_in_prog_h)
        `FF_RESET_P(b_clk_l, ~inval_check_h, inval_check_h, inval_write_h)
        `undef CHIP_CAK
    `else
        // ADK p.32 explicitly defines this RS state and both reset sources.
        wire prefetch_h = ~prefetch_l;
        assign _seq_pref_clear_h = ~prefetch_h | proc_init_h;
        assign _seq_inval_j_h = ~mmux_sel_s1_h & ~snapshot_cmi_l &
            (~mem_req_h | (add_reg_ena_h & reset_add_ena_h));
        wire _seq_cyc_reset_h = status_val_h | proc_init_h;
        `RSFF(add_reg_ena_h, _seq_cyc_reset_h, cyc_in_prog_h)
        `undef CHIP_ADK
    `endif
`endif

// Keep the experimental FPGA request-spacing qualification ahead of
// the prefetch delay as well as ADD REG ENA. A newly asserted prefetch
// must not reclassify an outstanding write completion as an XB fill.
`FF_RESET_P(b_clk_l, _seq_pref_clear_h, (prefetch_h & status_valid_l), prefetch_del_h)
`JKFF_P(b_clk_l, _seq_add_j_h, reset_add_ena_h, add_reg_ena_h)
`JKFF_P(b_clk_l, _seq_inval_j_h, snapshot_cmi_l, inval_check_h)
