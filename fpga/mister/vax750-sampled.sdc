# The sampled-state KA750 core, its memories, host interface and video all
# use the framework-derived core PLL clock. Former DEC clock/strobe nets
# are data/enables, not FPGA clock pins. Keep every core/display path timed.
derive_clock_uncertainty
