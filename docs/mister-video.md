# Native XGA display

The core renders 1024x768 at 4:3, using VESA XGA timing: a 65 MHz pixel clock,
1344 clocks per line and 806 lines per frame, approximately 60.004 Hz. HS is
negative for pixels 1048-1183; VS is negative for lines 771-776. These are native
rendered pixels, independently of the MiSTer scaler's selected HDMI mode.

The original core PLL supplies two related outputs: 25 MHz for CPU/RDM/memory
interfaces and 65 MHz for video. No DEC strobe becomes an FPGA clock. Core
timing, maintenance recovery and TU58 character spacing retain their previous
timebase. Both generated clocks are constrained. Video-to-host measurement statistics
use a two-stage observation synchronizer. Only its first stage is exempt from
setup and hold analysis; the host read mux remains timed. The MiSTer OSD
configuration and HDMI measurement enable use the same two-stage CDC
pattern. The scaler measurement clock is never gated by host configuration.

## Display boundary

Terminal character RAM uses one write port on the core clock and an unconditional
registered read port on the pixel clock. The previous conditional read caused
Quartus to implement all 29,568 character bits in logic registers.
Cursor, row origin, mode and display status pass through observation snapshots:
one source-clock register and two pixel-clock registers. Panel controls and
bus-monitor data use the same boundary. Running multi-bit observations can
briefly mix values; stopped values settle. No CPU decision uses displayed data.

The paper uses a 32-line buffer and a 24-line viewport that follows the cursor.
Both 80 and 132 columns use the same text height and 22-pixel line pitch.
Only horizontal pitch changes: eleven pixels for 80 columns, seven for 132.
Both use the public-domain Fixed 6x13 font, scaled vertically identically.
Registered geometry ROMs resolve pixel coordinates before the character RAM
address stage. The four-cycle terminal pipeline is matched by the panel,
bus monitor and raster sync outputs. The panel registers the cartridge
label geometry before the character mux and font ROM to meet pixel timing.
Narrowing clamps
an off-screen cursor; changing width preserves the character buffer without
reflowing existing lines. Font source and notice are in `third_party/x11-fixed`.

## Native panel detail and RAM use

The 1024x208 panel preserves the original layout and aspect. Geometry is drawn
at fourfold supersampling and quantized to a four-bit palette. Labels use the
higher-detail Fixed font. The background ROM has 262144 four-bit entries;
thirteen live pointer positions share a 65536-entry, two-bit coverage ROM.
Lamp, cartridge and switch-label states remain live RTL overlays.
The red TU58 lamp follows the controller's data-transfer state through the
panel clock-domain snapshot. A mounted idle cartridge leaves it dark, and
the light clears when the transfer finishes, the cartridge is removed, or
the drive is reset. This approximates the tape-motion indicator described in
[EK-0TU58-UG-004, section 2.1.2](https://www.filibeto.org/dec/hardware/EK-0TU58-UG-004.pdf#page=19).

This replaces the older 131072-entry nine-bit artwork instead of doubling its
width and storing every overlay bit at the higher resolution. It limits the
additional RAM blocks required for the sharper panel. Quartus fit results,
rather than an artwork-size estimate, establish the final resource use.

## Verification

- A raster unit counts a full frame, active pixels, sync positions and widths.
- Terminal checks cover both wrap columns, all rows, scrolling, backpressure
  and width changes while core and pixel clocks advance independently.
- Panel RTL checks cover lamps, cartridge text, switch labels and pointer masks;
  the preview is captured from the actual RGB output.
- The original RDM/ECKAA WBUS regression captures both complete 1024x768 modes
  on the prepared synthesis RTL; the original VAX console and packaged CPU
  tests also run with independent 25/65 MHz clock stimulus.
- CI must fit and assemble the core, meet analyzed timing requirements and
  report zero unconstrained clocks before packaging an RBF.

CI pins Verilator 5.054 to the exact upstream commit recorded in
`fpga/mister/verilator.json`, matching local integration testing. The Ubuntu
5.020 package ran all six WBUS comparisons but failed the subsequent internal
column-mode observation. The display check remains enabled with the pinned
simulator; Icarus separately checks both wrap widths and width changes.

The PLL model is test stimulus. Hardware frequency, routing and resource
claims require the actual Quartus reports; physical MiSTer testing remains
separate from simulation.
