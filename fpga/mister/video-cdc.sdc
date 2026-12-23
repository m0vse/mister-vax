# Only the first stage of dedicated video observation/configuration
# synchronizers is exempt. All core logic and second stages remain timed.
set_false_path -to [get_registers {*|*_host_async* vs_host_async hdmi_vs_host_async}]
set_false_path -to [get_registers {*_osd|*_pixel_async*}]
set_false_path -to [get_registers {cfg_input_async cfg_output_async *_aspect_async*}]
set_false_path -to [get_registers {*panel_snapshot*|sample_async* *monitor_snapshot*|sample_async* *metadata*|sample_async* *terminal_selector*|sample_async*}]
