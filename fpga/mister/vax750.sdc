# sys/sys_top.sdc supplies board and PLL clocks. Keep VAX internal clocks
# related to the board oscillator; do not hide internal paths with false paths.
create_generated_clock -name vax_osc \
    -source [get_pins -compatibility_mode {emu|pll|pll_inst|altera_pll_i|general[0].gpll~PLL_OUTPUT_COUNTER|divclk}] \
    -divide_by 16 [get_registers {*|oscillator_divider[3]}]
derive_clock_uncertainty

# Only the human-facing status observer crosses into the video clock domain.
# Its first stage may sample changing buses; its second stage remains timed.
# No CPU/RDM/cache/control-store endpoint is covered by this exception.
set_false_path -to [get_registers {*|display_capture|sample_async[*]}]

# HPS video statistics are observation only. The two-stage synchronization
# boundary accepts transient samples; subsequent host read logic remains timed.
set_false_path -to [get_registers {*|video_calc|*_host_async[*]}]

# The framework's OSD settings and HDMI configuration enable change at
# host-command rate. Only the first stage of their synchronizers is exempt.
set_false_path -to [get_registers {*_osd|*_pixel_async[*]}]
set_false_path -to [get_registers {cfg_input_async cfg_output_async}]
# The display snapshots carry only human-facing observations.
set_false_path -to [get_registers {*|panel_snapshot|sample_async[*] *|monitor_snapshot|sample_async[*] *|metadata|sample_async[*] *|terminal_selector|sample_async[*]}]
