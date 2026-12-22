# sys/sys_top.sdc supplies board and PLL clocks. Keep VAX internal clocks
# related to the board oscillator; do not hide internal paths with false paths.
create_generated_clock -name vax_osc -source [get_ports FPGA_CLK1_50] \
    -divide_by 16 [get_registers {*|oscillator_divider[3]}]
derive_clock_uncertainty
