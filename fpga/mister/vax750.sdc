# sys/sys_top.sdc supplies board and PLL clocks. Keep VAX internal clocks
# related to the board oscillator; do not hide internal paths with false paths.
create_generated_clock -name vax_osc \
    -source [get_pins -compatibility_mode {emu|pll|pll_inst|altera_pll_i|general[0].gpll~PLL_OUTPUT_COUNTER|divclk}] \
    -divide_by 16 [get_registers {*|oscillator_divider[3]}]
derive_clock_uncertainty
