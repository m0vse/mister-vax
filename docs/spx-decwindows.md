# SPX and the DECwindows login screen

## Reproduction on MiSTer

Use the VAXstation 3100 Model 30 with 32 MiB, serial TTA3 and the
same VAX/VMS 5.5-2 DKA100 system disk and watch image. Leave Ethernet
disconnected. Change only the graphics core and matching option ROM
between boots. Wait for the new DECW$SERVER_0_ERROR.LOG to identify
the driver and report entry to the dispatcher. Verify the actual
Start Session image independently. The log alone cannot establish
whether anything was drawn.

| Build | Driver and result |
| --- | --- |
| SPX114 | scn$InitOutput and dispatcher, black display |
| GPX112 | gpx$InitOutput and dispatcher, complete colour Start Session window |

On SPX114 with OpenVMS 7.3, the visible 1280 by 1024 framebuffer
contained 1,284,152 pixels of index 0 and 26,568 of index 255.
With 5.5-2 the corresponding counts were 1,275,231 and 35,489.
Both histograms were sampled after startup. A histogram alone cannot
distinguish an old console image from a two-colour drawing. The more
specific evidence is the absence of a corresponding draw operation
in the accelerator and the presence of new data in offscreen memory.
The display changed when stopping the server, and the console remained
able to draw. Neither a CPU halt nor an unresponsive disk explains
all these observations.

## Evidence for the missing drawing path

* [Digital's SPX announcement](https://decnotes.datacellar.net/showtopic.php?conf=1700&topic=1073753883&userno=1672)
  describes the option as a scanline processing accelerator. Its native
  1280 by 1024 display and the MiSTer scaler output are distinct.
* [NetBSD's VAX driver](https://github.com/NetBSD/src/blob/trunk/sys/arch/vax/vsa/spx.c)
  defines SPX_MPC at 21FC. SPX_blkset programs coordinates, stride,
  destination, colour and a ROM entry point. The driver identifies
  19 and 1A as fill and copy operations. This is the basis for the
  original [accelerator subset](../devices/spx/ka42_spx.v).
* [9track's independent SPX emulator investigation](https://9track.net/simh/video/)
  distinguishes framebuffer access, queued register writes, bitmap
  streams and DECwindows loading its own ScanProc programs. This is
  independent support for looking beyond the ROM operations. It
  does not document the opcode encodings or prove individual register
  interpretations.

SPX114 implements the scan store for readback, with writes through
offsets 12C and 3F8. It has no general execution unit for these words.
It recognises a fixed set of operations at 1FC. The board forwards
only the low 12 bits of a queued scan destination to that engine.
This drops the distinction between the D and E parameter banks even
though their values are retained for CPU reads.

The 5.5-2 trace repeatedly showed 1208, D7B8, 23E8, D7C0, E330,
E310, 11EC and 0100 writes. The 7.3 trace contained 639C and 6010
entry points, then D330 and E324 pairs, including widths and heights
consistent with window borders. Neither entry point launches an
operation in SPX114. A queue that accepts these writes and then goes
idle can leave the display unchanged. The meaning of each parameter
requires tests against the real driver sequence.

## Keep the faults separate

The earlier packed transfers blocked the server in a polling loop.
SPX111 advanced past a 448-byte readback. SPX114 also handled an
upload published while FIFO 0 was stopped. Its read and write
pointers agreed and offscreen data appeared at offset 147E40.
These are necessary steps, but neither proves that a subsequent
operation copied the glyph to the visible display. See the
[transfer regressions](../tests/ka42_spx_board_tb.sv).

A GPX line fetch that misses its deadline can blank the line while
horizontal and vertical timing continue. An intermittent monitor
blackout requires separate measurement of the scaler output and
HDMI link. It does not explain a reproducible SPX-specific command
path with unchanged display memory.

## Replaying the 5.5-2 drawing commands

SPX115 recorded 16,384 accepted FIFO 0 register pairs with the full
16-bit bank and 32-bit value. The visible screen still had only indices
0 and 255. For a controlled replay, start with a cleared visible area,
seed only offscreen memory from after startup, then replay 3,377 register
pairs from initial setup to the first caret. This excludes the actual
bitmap streams, so it cannot reconstruct scratch buffers reused between
uploads. In particular the large logo needs testing on hardware.

The [queued drawing engine](../devices/spx/spx_draw.v) recognises these
operations from the trace. Values are hexadecimal.

| Entry | Trigger | Observed behaviour |
| --- | --- | --- |
| 608F | E310 or E324 | Fill from the relative origin in D330 to an exclusive endpoint or by extent |
| 639C | E310, E324 or D31C | Selected rectangle and orthogonal line operations as directed by D7A4 or E7A4 |
| 6010 | E310 or E324 | Expand a source plane into indexed foreground and background pixels |
| 21B0 | CE70 | Advance the text position and expand a packed glyph from offscreen memory |

For example, the server programmed origin (563,447) and extent
225 by 26 for the username field. CE70 writes use the high half for
advance and the low half for displacement in 16-byte units from D7C0.
The simulated frame shows a legible Username label using four bytes
per glyph row and low bit first. The new board tests use synthetic
glyphs and verify the individual bytes, clipping and queue order.
No trace, guest data or option ROM is required for the tests.

The interpretation is provisional. The subset cannot execute arbitrary
uploaded code. Tiled fills, diagonal vectors, more raster operations
and overlapping window copies need further traces and tests.

## FIFO and palette results

SPX116 stopped after drawing the backgrounds and borders. The driver
wrote 4000 to the FIFO 0 threshold and 00888910 to the interrupt mask.
All 16,384 bytes were free. The core stored the threshold but generated
no notification. Matt Burke's [SIMH SPX implementation](https://github.com/simh/simh/blob/master/VAX/vax4xx_ve.c)
also identifies bit 8 as FIFO 0 at or above threshold. SPX117 latches
an event on the rising enabled comparison for nonzero thresholds.
This allowed the command stream to reach the repeated caret operation.
VUPS+ on 5.5-2 measured 2.79 on SPX116 and 2.76 on SPX117.

SPX117 visible memory then contained 7,249 pixels of index 0,
1,243,187 of index 1 and 60,284 of index 2. Every RGB byte in the
MiSTer capture was zero. SPX118 traced the direct Bt459 ports. VMS
enabled all planes and cleared all 256 colours. It subsequently wrote
the cursor colours but did not restore the main palette via those ports.

The FIFO trace contained a distinct table with addresses 3F140020,
3F140050 through 3F142FF0 in steps of 48 bytes. The corresponding
0238 data words included 07000000, 07FFFFFF and 078F6900. SPX119
models these as BGR colours in the first field of each entry, committed
by a queued 239C store. It shares palette RAM with the direct ports.
This is an inference from the driver sequence. Table relocation,
other fields, component enables and reload at vertical blank remain
unverified.

## SPX119 hardware check

The 1280 × 1024 MiSTer output showed the blue DIGITAL logo, readable
Start Session text, both fields and buttons. The visible index counts
matched SPX117 exactly. Typing echoed in Username and login opened
Session Manager and FileView. SHOW USERS on TTA3 reported two
interactive SYSTEM processes. Some filenames, title bars and window
decorations were incomplete. Window movement and menus still need
verification. GPX remains the recommended desktop build.

The core used 31,056 of 41,910 ALMs with 0.253 ns minimum reported
slack. VUPS+ over TTA3 with Start Session active reported 2.74 over
41.99 CPU seconds. All these results apply to VAX/VMS 5.5-2.

## FileView on VAX/VMS 5.5-2

The SPX120 diagnostic build captured 16,384 accepted register writes
after login. Replaying those writes against the final offscreen cache
reproduced the SPX119 desktop histogram and missing filename sections.
The replay cannot reproduce earlier contents of reused scratch buffers.

* Only 703 of 1,315 CE70 glyph writes followed 21B0 directly. The
  remainder resumed after 03B7, 03C7 or zero. Keep the glyph position
  across those flushes. CEB0 adjusts the pen by a signed pixel count.
* The window border fill used 608F with subentry 0050. Register 400C
  pointed at a list in longwords. Each 16-byte record starts with the
  top left and exclusive bottom right corners. A pair of 7FFF7FFF
  words ends the list. Intersect each strip with the fill rectangle
  so the background and title text inside it survive.
* Entry 6010 with reverse traversal and E310 copies indexed pixels
  from the lower right. The title bar buttons use this operation.
  Scrollbar outlines use D308 for axis-aligned and diagonal edges.
* The pointer glyph begins at row -13 with a 32-byte pitch. Interpreting
  the row as unsigned displaced the image by 2 MiB. MiSTer contained
  the discarded pixels at 37C7E0 and VMS loaded a blank cursor into
  the Bt459. The board regression checks both destination addresses.

These command interpretations come from observed driver traffic.
The clip-list walker bounds its reads to 1,024 records. General
polygon drawing and arbitrary ScanProc programs remain outstanding.

SPX121 used 32,250 ALMs with minimum reported slack of 0.158 ns.
The pointer appeared on the Start Session screen. FileView displayed
filenames, directory, scrollbar arrows, borders and title-bar buttons.
TTA3 VUPS+ reported 2.76 in 41.73 CPU seconds with the desktop open.
Dragging the window left trails and displaced contents. The initial
render therefore covers only stationary windows.

## Repainting and pointer alignment

SPX122 recorded a controlled 52-pixel move down and right. VMS issued
paired outline operations with 601023DC and plane mask 01010101,
then a reverse copy with both pitches set to 1280. The source address
0A2FBF is the exclusive bottom-right corner (703,521). The target
rectangle runs from (149,174) to (755,573). The following 2147 operation
loads the 16 × 16 desktop pattern and 03B2 fills the exposed areas.
The 2268 and 226C values track the starting column and row modulo 16.
The newly exposed Session Manager text uses 005F21CB and a clip list
to avoid drawing through FileView. Regression tests cover the paired
inversion, directional copies, a split glyph and tile wrapping.

With the old Bt459 origin (360,37), moving the pointer to the lower
right stopped the arrow outline at (1214,1017). A centred pointer
had position registers (935,543). Both observations imply an origin
of (295,31) for this VMS mode. Other video timings need verification.

### SPX123 on MiSTer

VAX/VMS 5.5-2 booted automatically from DKA100 with 32 MiB. The pointer
was centred at login. Views opened under the pointer at (270,152)
and again after the 52-pixel diagonal move at (322,204). Moving FileView
back restored the surrounding desktop. Comparing captures before and
after the round trip found 35 changed pixels outside the window, all
inside the original pointer footprint. This tests persistent trails,
not transient tearing during scanout.

Quartus used 33,321 of 41,910 ALMs and reported minimum slack of
0.247 ns. Three VUPS+ samples over TTA3 with the desktop open took
41.72 CPU seconds in total (2.76 VUPS). Wider desktop coverage,
other screen timings and OpenVMS 7.3 remain unverified.
