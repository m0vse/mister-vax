# The core uses the 25 MHz PLL output; video uses the related 65 MHz output.
# Observation snapshots register core signals before crossing to pixel clock.
# Both clocks and functional paths remain timed. The dedicated first-stage
# video synchronizer exceptions are appended during project preparation.
# Former DEC clock/strobe nets are data/enables, not FPGA clock pins.
derive_clock_uncertainty
