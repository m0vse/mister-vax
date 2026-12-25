// Both outputs are derived from the same reference. TimeQuest derives
// the relationship and times all paths between the two domains.
module pll(input wire refclk,rst,output wire outclk_0,outclk_1,locked);
    // Preserve the hierarchy matched by sys/sys_top.sdc. Both related
    // clocks belong to the same core group, separate from HDMI and HPS.
    ka750_clocks pll_inst(.refclk(refclk),.rst(rst),.outclk_0(outclk_0),
                          .outclk_1(outclk_1),.locked(locked));
endmodule

module ka750_clocks(input wire refclk,rst,output wire outclk_0,outclk_1,locked);
    altera_pll #(
        .fractional_vco_multiplier("false"),.reference_clock_frequency("50.0 MHz"),
        .operation_mode("direct"),.number_of_clocks(2),
        .output_clock_frequency0("20.000000 MHz"),.phase_shift0("0 ps"),.duty_cycle0(50),
        .output_clock_frequency1("65.000000 MHz"),.phase_shift1("0 ps"),.duty_cycle1(50),
        .pll_type("General"),.pll_subtype("General")
    ) altera_pll_i(.refclk(refclk),.rst(rst),.locked(locked),.outclk({outclk_1,outclk_0}),
             .fbclk(1'b0),.fboutclk());
endmodule
