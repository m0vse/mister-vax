# Test-image evidence

Source revision: `@REVISION@`.

This archive requires a successful Quartus fit and analyzed internal timing,
zero unconstrained clocks and combinational loops, the existing original-ROM
initialization/06B comparisons and the established FPGA diagnostic baseline.
The baseline retains diagnostic 024 as an existing failure.

The actual MiSTer RTL must also pass CPU-register commands, longword/byte/word
RAM writes, forced cache-miss reads and nonexistent-memory recovery through the
original console ROM, PS/2 keyboard, CMI slave and production DDRAM adapter.
The DDRAM slave model introduces backpressure and variable read latency.
The console transcript and captured combined panel/terminal image are included.

Installed RAM sizes range from 128 KB to 14 MB, with 2 MB selected by default.
Changing capacity clears RAM; panel/service reset preserves it.

The package replay checks all distributed diagnostic files through the actual
MiSTer downloader and validates their 54 comparisons and front-panel wiring.

This evidence comes from simulation and FPGA compilation. This RBF has not yet
been tested on a physical MiSTer. Physical I/O timing, full cold boot, ECC,
memory-controller registers and OS boot remain outside this test image.
