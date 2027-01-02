# CVAX and the VAXstation 3100

The VAXstation 3100 Model 30 (KA42-A) runs VMS 5.5-2 with a
[monochrome DECwindows desktop](ka42-disk.md#vms-on-the-workstation)
and an independent serial login. The F12 menu selects the
[installed memory](ka42-disk.md#installed-memory) at reset.

The [Monochrome console](ka42-disk.md#monochrome) reads video RAM
through the existing DDR controller. The keyboard and mouse use the
local DZ ports while the physical UART remains on line 3. The board
regression samples pixel output after the cursor and display origin
have been applied.

## Planned color graphics options

| Option | Module | Status |
|---|---|---|
| GPX | VS40X-PA | 8PLN V1.3 console and TEST 4 on MiSTer |
| SPX | WS01X-GA | KA42 bus simulation, SPGFX TEST 4 in progress |

The [Model 30/40 graphics options](https://gunkies.org/wiki/VAXstation_3100_Model_30/40)
belong in separate device directories. The current FPGA image retains serial
and monochrome. GPX is disabled in that image. The GPX RBF fixes the console to colour and
keeps the DZ terminal, keyboard and mouse. Switching RBFs restarts the whole machine.

### SPX accelerator

The [SPX accelerator](../devices/spx/ka42_spx.v) implements the
rectangle commands used by the [NetBSD SPX driver](https://github.com/NetBSD/src/blob/trunk/sys/arch/vax/vsa/spx.c).
It accepts longword writes in the 39302000 hex register page and reports
completion in bit 1 at 39B00018 hex. The test in `make cvax-seq-test`
uses a 1280 × 1024 indexed display with a 1280-byte stride, exercises
overlapping copies and expands off-screen font bytes to foreground and
background colours. It inserts memory stalls on both reads and writes.

Aligned scrolling copies can transfer eight pixels per beat.
Other operations can still require individual pixel accesses. SPGFX probes exercise
per-lane masks, clipping, selected-plane expansion and Boolean raster
operations. The model does not implement every mask or transfer mode. Completion timing and reverse endpoints are
inferred from the driver. The [board model](../devices/spx/ka42_spx_board.v)
connects the processor to a 4 MiB aperture in simulation or DDR3.
The 2048 addressable display rows occupy the first 2.5 MiB.
The CPU window starts at 38000000 hex. Four 16 KiB transfer queues
share storage with direct access windows spaced 32 KiB apart. The
ROM exercises indirect register payloads and semaphore delivery. When SYSBOOT writes a console glyph through FIFO 3, the queued transfer
command switches the parser from address/value pairs to packed pixels.
The console entries use inclusive endpoints. The reader resumes command
fetches after the last row, even if the host keeps polling the free count.
The board test checks a trailing semaphore and reads back the final row.

The Bt459 ports implement indirect
addressing, palette triplets, the pixel mask and a 64 × 64 cursor.
The bus test checks pixel colours at the corners and after cursor overlay.
The nominal 66 Hz refresh follows the [SPX/VRT19 specification](https://decnotes.datacellar.net/showtopic.php?conf=1700&topic=1073753883&userno=1672).
The simulation reports programmed vertical blanking and sync, line parity,
and separate start and end events. It models the horizontal comparator
samples using clock ratios inferred from the SPGFX V1.3 sweeps. These
timings remain provisional. The nominal raster runs independently of
the timing enable bit. The model stores the Bt459 blink, crosshair and
signature registers, but does not yet draw blink or crosshair effects
or accumulate video signatures. The MiSTer build stores 4 MiB of display memory at DDR byte
address 0x31400000. Each visible row uses five bursts of 32 beats.
Between bursts a pending CPU or accelerator request gets a turn while
the row has consumed fewer than 88 clocks of overhead. At a 20 MHz bus
clock the row budget is 288 clocks, including 160 payload beats.
The output uses a 100 MHz pixel clock and 1440 × 1052 total pixels
for a 1280 × 1024 active image at approximately 66 Hz.

Set `KA42_SPX=1` when running `mister/ka42/prepare.sh` with the MiSTer
template. The [diskless launcher](../mister/ka42/VAXstation-SPX.mgl)
expects `_Computer/VAXstationSPX.rbf` and the locally assembled
`games/VAXstation/VAXstationSPX.rom`. Run
`make ka42a-mister-test KA42_SPX=1` to exercise a short VAX program
and check the full output frame under memory stalls. This test replaces
the firmware entry point in simulation. Run the separate ROM test below
to exercise DEC’s diagnostics.

SPGFX V1.3 occupies slot one with two bytes per longword. The
[SIMH board model](https://github.com/simh/simh/blob/76ffa0377bad16046f6d5e45027587b31e3f873a/VAX/vax4xx_ve.c)
is a register reference. Prepare the KA42-A, RZ/RZ and CVAX inputs
as for GPX. The following development test runs the original firmware
and reports failure until the power-up test, standalone TEST 4 and
TEST 50 all succeed.

```sh
python3 -B tools/check_ka42a.py --fetch --spx
make vaxstation-3100-m30-spx-test
```

The 4 MiB serial run returns to the prompt with `000F.1E12`.
SPGFX expected `00FC1503` and read the unchanged Bt459 seed
`00111111`. The ROM reached this point after testing sloped edges,
integer lines and framebuffer transfers. The FIFO path handles packed longwords
and advances by the programmed stride for successive glyph rows. The board test writes an offscreen word
through FIFO 0 and reads it back through FIFO 1 under DDR stalls.

The 4 MiB serial simulation exercises direct and masked register
accesses, the 80-longword scratch banks and the indexed 48-bit scan
control store. The accelerator implements selected commands directly.
It does not execute the uploaded scan microprogram. Interrupt
behaviour at `39302180` and the active-low indication in `39BC0000`
are inferred from the ROM. Full scan processor register readback and
operation remain incomplete.

On MiSTer with 32 MiB, SPGFX reported `000F.0633` during TEST 4.
TEST 8 also failed intermittently, sometimes requiring a manual
`B DKA100`. OpenVMS 7.3 reached a TTA3 login. The SPX driver uses
FIFO 3 for console text and FIFO 0 for DECwindows commands. Direct
writes to FIFO RAM publish data when software advances the put pointer.
Indirect writes must preserve the address across a pause before the
payload. After the upload, the server queues a write to TBC offset
`0C` and waits for both FIFO pointers to clear. On MiSTer the pointers
stayed at 12 and the server spun at `008B149B`. The regression now
checks that retiring this command resets the selected queues before
the normal read pointer increment. With this fix on MiSTer, the X server
loaded ScanProc colour support and entered the dispatcher.

The next wait was at `008B1484` polling CSR bit 11. The trace showed
`3900E7B8=3D17CBF0`, stride 32, inclusive endpoints (0,0) to (31,13),
`391001FC=239C` and `39200004=40000000`. FIFO 0 PUT and GET both
reached 64 bytes with the stream still active. The original byte-per-pixel
path expected 448 bytes. For the masked plane upload the model
treats a queued `239C` command as a bitmap. It expands each longword starting with bit zero, merges
four pixels at a time using the plane mask at `21F0` and discards
unused source bits at each row boundary. The 14 rows consume 56 bytes
and leave eight for the reset. This interpretation is inferred from
the transfer size and register writes. Direct `239C` readback still
transfers bytes. The board test checks all 448 output pixels, and the
MiSTer simulation checks a short row under DDR stalls.

SPX107 passed that wait on MiSTer. A later queued `239C` transfer
with all planes selected stopped at `008B149B` waiting for the queue
pointers to reset. The driver split 100 bytes into 64 bytes followed
by 36 bytes and the eight-byte reset. The controller had interpreted
the first part as a bitmap and tried to run the tail as commands.
The board regression checks both parts, all 100 destination bytes
and the reset.

SPX108 got through that transfer, then stopped with PUT 40 and GET 36
on a 32-byte upload with mask `01010101`. The VAX display driver writes
`040A4248` to `21EC` for a one-bit bitmap and `848B4208` for byte pixels.
Both can update a single plane. The model uses bit 6 to distinguish
these observed formats and preserves unselected bits on masked uploads.
The regression checks that the 32 bytes are followed by a complete
eight-byte reset and both pointers return to zero. Other pixel formats
still need verification.

SPX109 reached the OpenVMS 7.3 dispatcher but left the screen black.
The driver requested a 32 × 14 byte readback using command 214D. It
selected FIFO 1 with queued control writes, supplied the base at E7B8
and packed the inclusive limits in E300. SPX111 advanced past the
448-byte readback. Its trace then showed a 239C upload which set
E300 to 0003001F (32 × 4). The producer stopped FIFO 0, supplied
ten address/value pairs, wrote 128 bytes directly to FIFO RAM and
published PUT 208 before enabling consumption. The regression verifies
the readback count, returned space after GET, all 128 upload bytes and
the final pointers. See the [DECwindows trace and replay](spx-decwindows.md).
SPX119 reached the colour login and FileView on VAX/VMS 5.5-2.
SPX121 restored filenames, window frames, scrollbar outlines and the
Bt459 pointer on 5.5-2. SPX123 verified pointer alignment, the Views
menu and a FileView round trip. Queued drawing support remains partial.

During shutdown the CPU stopped at `812AAB9E` accessing `3930E7B0`.
The model now provides register storage for the D3, D7, E3 and E7 pages
in the `3930xxxx` window. Queued writes and direct accesses share this
storage. Register side effects beyond the specific commands modelled
here remain provisional.

Inspect `build/cvax/spx.txt` and `build/cvax/spx.log`. No option ROM
is included in the source tree.

### GPX and TEST 4

The simulation places the 64 KiB 8PLN image in slot one at 20140000 hex,
one byte per longword. RZ/RZ stays in slot zero. The GPX device at 3C000000
models the subset of Dragon and Viper operations exercised by the console,
including plane masks, packed and indexed transfers, blits, scrolls, FIFO
display lists, compression, the Bt458 palette and overlay ports, and DC503
cursor feedback. The FIFO interrupt uses source 2, vector 248 hex. Source 3
continues to serve vertical sync.

Run `make cvax-seq-test` for the ROM-free register and stream tests. For
the firmware test, prepare the CVAX store as for `ka42a-powerup`, then run

```sh
python3 -B tools/check_ka42a.py --fetch
python3 -B tools/check_ka42a.py --fetch --rzrz
python3 -B tools/check_ka42a.py --fetch --gpx
make vaxstation-3100-m30-gpx-test
```

The local images are checked against [the reference hashes](cvax-references.tsv).
The test requires `4...` during power-up and again after entering `T 4`
on the serial console. It then checks `T 50` for `8PLN     0000.0001`. Inspect `build/cvax/gpx.txt`
and `build/cvax/gpx.log`. Other power-up warnings are independent of this
check. No host-side pass code is supplied to the VAX.

An uninterrupted 16 MiB simulation with unmodified KA42-A and 8PLN V1.3
firmware passed both runs and returned to the prompt. The device handled
5,423,927 reads and 1,377,698 writes. The fast serial simulation also
reported E, D, C, 8, 7 and 6 warnings. The result covers the graphics
option only.

With a local keyboard the GPX firmware prints its language menu in white
on black. The DDR-backed device simulation reached `>>>` after selecting
English. This required the CVAX integer TST instructions to clear carry
after a compare, otherwise the ROM reset the row before each character.

The simulation uses 2 MiB of planar video memory for 1024 × 2048 indexed
pixels. It applies scrolls at frame boundaries and samples the colour output
for diagnostic feedback. The green sync pedestal, right edge hold, off-screen
reads and partial-word flush are inferred from the diagnostic. Subpixel
timing and arbitrary raster operations remain unverified. Useful register references include the SIMH
[KA4xx graphics board](https://github.com/simh/simh/blob/76ffa0377bad16046f6d5e45027587b31e3f873a/VAX/vax4xx_va.c)
and [graphics processor](https://github.com/simh/simh/blob/76ffa0377bad16046f6d5e45027587b31e3f873a/VAX/vax_gpx.c).

### Experimental GPX build

After preparing the microcode and all three ROMs above, use the same
MiSTer template checkout as the base build. Run from the repository root.

```sh
stage=$(KA42_GPX=1 sh mister/ka42/prepare.sh "$MISTER_TEMPLATE")
(cd "$stage" && quartus_sh --flow compile VAXstation)
make ka42a-mister-test KA42_GPX=1 MISTER_TEMPLATE="$MISTER_TEMPLATE"
```

The GPX diagnostic build fitted the DE10-Nano with Quartus Prime Lite 17.0.2.
It used 34,118 of 41,910 ALMs (81%), 456 of 553 RAM blocks (82%) and
43 of 112 DSP blocks. The minimum reported slack was +0.237 ns. The
palette readback and display ports use six separate RAM blocks. Merging
them into registers pushed the earlier build to 91% logic and routing failed.

The diskless hardware test reached the language menu after Ctrl-C at
the ESA0 boot device question. Selecting 3 and Return gave the console
prompt. `T 4` ran the 8PLN self-test and `T 50` reported
`8PLN     0000.0001  V1.3`. Clock, NVR and SCSI warnings with the
battery file and disks absent are separate from this result.

The VMS 5.5-2 installer reads the watch chip during GPX console setup.
On a system translation miss, the CPU can request the next operand
specifier while its current page frame still points to the watch chip.
Only `physical_request` authorizes a DDR instruction read or an address
range check. The internal `request` also drives page walks. The
`watch_fetch` test in `make cvax-seq-test` exercises the eviction with
`MOVL (R2)+,R3` and checks the refill and autoincrement. With 16 MiB on MiSTer the
read-only installer used to stop at PC `80EE2211` before the VMS
banner. The corrected build reached the VAX/VMS 5.5-2 date prompt
after `B DKA0` with no NVRAM file or system disk attached.

The installed DKA100 system subsequently waited in the workstation
driver at `8059EA02`, testing bit 6 of the ADP status word at `3C000006`.
The final firmware glyph can leave a word in the ID register. After
address completion the driver must be able to write a new word even
while the old one remains readable. With independent transmit and receive
flags, the simulated DKA100 boot reached the date prompt with no
battery-backed clock image. With the saved clock and DKA100 settings
on MiSTer, VMS subsequently reached multi-user startup and the separate
TTA3 login prompt. The DECwindows server drew a pointer but the window
was incomplete.

Replaying the VMS drawing commands against the DDR-backed simulation
now renders the Digital logo and the Start Session window in colour.
The Dragon snapshots the index registers for each blit. Transfers split
at both source and destination word boundaries, including reverse copies.
The Vipers can use their own plane or a shared plane, and source 2 supplies
the repeating desktop tile. The display list waits for a blit to complete
before changing its registers. Replay checks drawing only.

A fresh VMS 5.5-2 boot exposed an interrupt race that replay missed.
VMS resets the FIFO pointers together, publishes a nonempty list with
a word write to PUT, then enables the threshold interrupt. Carrying the
old empty event over to the new list let VMS reuse the queue before
the final letters were drawn. The GPX register test now checks that
sequence against both memory backends.

With the stale event cleared, the 16 MiB CVAX simulation booted the
existing DKA100 installation through DECwindows startup. At 1.77 billion
clock cycles the 1024 × 864 framebuffer and Bt458 palette showed the
complete blue Digital logo, Start Session title, Username and Password
fields, OK and Clear buttons and copyright text. Disk writes stayed in
a volatile simulation overlay. The same boot passed on the DE10-Nano with the
GPX build from `5696bcc`. After an orderly shutdown and core reload,
KA42-A V1.3 booted the existing writable DKA100 disk using its saved
NVRAM settings with Ethernet disconnected. MiSTer captured the complete
1024 × 864 Start Session window, blue logo and pointer. A subsequent
login reached Session Manager and FileView. Moving FileView left two
copies on screen. Pointer motion and the independent TTA3 session still
worked, but window selection stopped. VMS reported the server waiting
on a local event flag and an empty GAA0 request queue. Disabling the
MiSTer display preset during the fault did not restore selection. The
diagnostic build subsequently booted DKA100 to Start Session and
reported an empty GPX FIFO with matching put and get pointers.

With the preset disabled from boot, moving FileView reproduced the
fault. The queue drained to PUT = GET = 0080 after a 16 × 16 packed
transfer to (224, 2016). The interrupt register read 80 hex. The
controller previously never latched pixel completion. The new test
checks that this event survives late interrupt enable and that a packed
read waits for its final word. A missing flag alone does not identify
which event the server was waiting for.

The GPX scanout now offers one pending CPU or GPU transaction between
16-beat DDR bursts. It keeps priority after a slow burst or when a line
accumulates 96 cycles without video data. The 100-line regression in
`make cvax-seq-test` checks the pixels with continuous CPU and GPU
traffic at read latencies of 5 and 22 cycles. In a separate synthetic
workload with a CPU read every 31–47 idle clocks, completed reads rose
from 431 to 725 and the longest wait for scanout fell from 185 to 23
clocks. This measures memory arbitration, not guest CPU performance.

The combined interleaving and completion build (`ba62805`) passed
TEST 4 and TEST 50 in simulation and booted DKA100 on MiSTer. Its
1024 × 864 Start Session capture matched the previous build byte for byte.
FileView still stalled. The completed transfer left the interrupt register
at 81 hex with both enables clear. SDA showed DECW$SERVER_0 blocked on
a request for a free command buffer. Its free list was empty and new
work remained queued.

GAA starts this operation by writing `00024700` to `3C000200`.
This sets the low control word to `4700` and enables pixel completion
in the upper word. Previously the high half was discarded. The GPX
regression now repeats the 256-pixel transfer with the prior completion
pending and verifies that the paired write raises an interrupt only
when the new transfer finishes.

On MiSTer, `4f44c0f` booted the same DKA100 disk with the display
preset off. FileView moved in both directions, the exposed area
repainted and the Views menu worked after each move. The controller
returned to display lists (CSR 0200) with equal PUT and GET pointers.
A strip of the bottom filename was visible below the old window.
The model had ignored the ADP clipping registers. Destination writes
now check each pixel against the signed bounds before wrapping the
framebuffer address. The minimum coordinates are inclusive and the
maximum coordinates are exclusive. Tests cover negative coordinates,
partial groups and reverse copies with local and DDR storage. The ROM
passed TEST 4 and TEST 50 in simulation. A new FileView test on MiSTer
is needed to determine whether clipping explains the remaining strip.

Two VUPS+ runs with this desktop open before interleaving measured 2.63 and 2.62 on TTA3.
After interleaving, a TTA3 run with FileView stalled measured 3.32
(11.57, 11.52 and 11.61 CPU seconds, 34.70 combined). The serial-only
3.56 figure comes from an earlier build. These measurements
do not isolate the effect of the server, display reads or the guest clock.

For board diagnosis the KA42 mailbox at `0x311fe000` samples the CPU
even with Ethernet disconnected. In 64-bit slot 5 the low word is PC.
The high word contains the KA42 tag (bits 31–24), reset and fault
(23–22), unsupported operation, invalid fetch, memory valid, write,
ready, complete, advance, GPX wait, SCSI A and B stalls, buffer wait
(21–11), and micro-PC (10–0). Slot 6 holds the current bus address
above the last SCSI A LBA. The mailbox can skip intermediate instructions.

GPX diagnostic builds also publish a rotating set of eight register
samples in slots 768–775, beyond the Ethernet payloads. Run
`python3 ka42_gpx_status.py` on MiSTer using the
[read-only tool](../tools/ka42_gpx_status.py). Each poll samples
one page, so compare successive readings when diagnosing a stall.
Reading the snapshots leaves the hardware registers and UART untouched.

The short board test substitutes a small program in the simulated system
ROM. It reads the word-spaced 8PLN socket, programs the palette, draws a
pattern and verifies the RGB pixels. Add `KA42_SCREEN_TEST=1` for the
much longer unmodified firmware run and PPM captures.

The GPX image needs the 448 KiB `build/ka42a/VAXstationGPX.rom`. The
standard image continues to use its 384 KiB ROM. Keep both ROMs local.
The [diskless launcher](../mister/ka42/VAXstation-GPX.mgl) expects
`_Computer/VAXstationGPX.rbf` and `games/VAXstation/VAXstationGPX.rom`.
It leaves the disks and battery file unmounted and Ethernet disconnected.
The console uses the LK201 and VSXXX ports. DZ line 3 remains available
as a serial terminal. Opening this launcher resets the computer.

### Framebuffer bandwidth

At [1024 × 864 and 60 Hz](https://www.vaxarchive.org/hardware/vs3100/index.html),
8-bit indexed GPX scanout consumes 53.08 MB/s before arbitration. A visible
line occupies 128 beats of the 64-bit DDR port. At 20 MHz those beats take
6.4 microseconds at peak throughput, within an approximately 18.2 microsecond
line period. The [GPX arbiter](../mister/ka42/ka42_gpx_video.sv) shares
DDR between the CPU, the drawing engine and the two scanline buffers.
It drains outstanding reads before handing the bus to another client.
The framebuffer occupies host bytes 0x31400000 through 0x315fffff.
The FIFO uses 128 KiB of on-chip memory. The pixel clock reads the
palette after cursor composition. F12 reports a missed line deadline.
The theoretical interface ceiling is 160 MB/s. Sustained throughput remains unmeasured.

The standalone [line reader](../mister/ka42/ka42_gpx_fetch.sv) issues eight
16-beat reads. Its [simulation](../tests/ka42_gpx_fetch_tb.sv) checks each
of the 1024 palette indices while filling the other bank. Each burst allows
eight clocks for competing traffic, two busy clocks and one command clock.
The following figures assume contiguous return data once the response begins.

| Additional wait per burst | Clocks per line | Time at 20 MHz | Within 364 clocks |
|---:|---:|---:|---|
| 8 | 280 | 14.0 µs | Yes |
| 16 | 344 | 17.2 µs | Yes |
| 20 | 376 | 18.8 µs | No |

These are synthetic delays. The [shared-port test](../tests/ka42_gpx_video_tb.sv)
also checks four complete rows and the cursor with simultaneous CPU reads
and GPX traffic. Check sustained bandwidth on the board under disk and
graphics load before drawing conclusions from these figures.

## CPU and microcode

[Bob Supnik's archive](https://simh.trailing-edge.com/dsarchive.html) has the [chip specification](https://simh.trailing-edge.com/semi/docs/cvaxspec.txt), [design specification](https://simh.trailing-edge.com/semi/docs/cvaxdesign.txt), [microcode documentation](https://simh.trailing-edge.com/semi/docs/cvaxudoc.txt), [sources](https://simh.trailing-edge.com/semi/cvax_ucode.html) and [tools](https://simh.trailing-edge.com/semi/ucode_tools.html). The design specification describes a 1,600 × 41-bit control store (8,200 bytes packed). The 45-bit assembly width in defin.mic is intermediate.

DEC MICRO2 1Q(01) assembled the 18 modules named in [b.com](https://simh.trailing-edge.com/semi/ucode/cvax/b.com), including [fpoint.mic](https://simh.trailing-edge.com/semi/ucode/cvax/fpoint.mic), omitted from the HTML index. The source defines CVAX.UREV = 6. Both passes completed with zero errors and warnings. All 1,590 logical words at 000–635 hex match between the listing and load file. The ULD body and all 571 listing lines containing `;=` placement annotations reproduced across fresh guest runs. Both are checked independently so a damaged placement directive fails verification even if the word values still agree.

## Reproduce the assembly

Use Python 3, Expect, a SIMH VAX-11/750 executable with TU and RQ support, and an installed VAX/VMS 4.7 RD54 development disk. The guest runs on a temporary copy of the supplied image, with a dedicated [CVAX] directory and no network or external disk writes. Use a clean image without prior CVAX2 outputs. A VMS installation kit alone is insufficient.

```sh
export CVAX_SIMH=/path/to/vax750
export CVAX_VMS_DISK=/path/to/development.dsk
python3 -B tools/microcode.py --model vaxstation-3100-m30 --fetch
make ka42a-verify
```

After the first fetch, `make ka42a` runs offline. With no environment variables, it reads `build/cvax/host/vax750` and `build/cvax/host/system.dsk`. The executable and all source inputs are checked against [inputs.tsv](../cpus/cvax/inputs.tsv). Keep DEC media, tools, sources and generated listings in the ignored local directories. The normal CI tests use synthetic inputs only.

The host concatenates the original source modules in DEC command order, pads 19,196 records to 128 bytes and supplies them and the assembler as separate read-only SIMH tapes. The guest assembles the combined input in VMS. The host reads ODS-2 variable records from the scratch disk, verifies both outputs, and writes these under `build/cvax/`.

| File | Purpose |
| --- | --- |
| `cvax2.uld` | Logical address and word records, followed by field definitions |
| `cvax2.mcr` | Assembly listing with source, allocation constraints and pass summaries |
| `assembly.json` | Module order and SHA-256 of the ULD after excluding the dated first line |
| `micro2.log` | Guest transcript including the MICRO2 completion message |
| `cvax2.u41` | DECSIM-style physical address and 41-bit word for each instruction in assembly order |
| `cvax2.map` | Logical to physical address translation and source labels |
| `cvax2.hex` | 1,600 dense 41-bit words for Verilog `$readmemh` |
| `cvax2.rows` | 200 word lines in ascending order, each with bit lines 0–327 from left to right |
| `allocation.json` | Branch counts, spare locations and artifact hashes |

## Physical control store

`make ka42a` runs MICRO2 and then the [local allocator](../cpus/cvax/calloc.py).
`make ka42a-allocate` rebuilds the physical outputs from an existing verified ULD and MCR without VMS.
`make ka42a-verify` recomputes and compares those outputs without changing them.
`make ka42a-test` also runs the [Icarus testbench](../tests/cvax_store_tb.v) against the real image.
CI uses generated test data.

`make ka42a-synth` checks Cyclone V memory mapping up to the LUT mapping stage.
Yosys 0.72 mapped this image to nine M10K blocks. Quartus fitting and timing remain unverified.

This implementation follows the [DEC allocation pipeline](https://simh.trailing-edge.com/semi/ucode/cvax/alloc.com)
for CVAX2 revision 6. It implements the directives used by that listing in Python.
The original PL/I and Pascal programs were consulted as source. No DEC-built U41 or mask dump was available for comparison.
The local first-fit algorithm can give different addresses to routines whose positions are flexible.
The ROM hash in the allocator checks reproducibility of this layout. It cannot establish a match to production silicon.

1. CALLOC1 rules recover 314 ALIGNLISTs, absolute positions and label relationships. Blank list entries leave slots available. Dispatch positions count only in the pattern's zero bits.
2. Fixed groups are reserved first. The allocator places related sets in 128-word pages, largest groups first among those with equal page choice. CALL must be followed by its return instruction on the same page because the hardware increments only seven bits (design spec §7.2.3).
3. Preserve all 12 hex digits from MICRO2 until encoding. The data path uses bits 44–17. The sequencer takes either an 11-bit physical jump or call destination, or a five-bit BCS and seven-bit page offset (§7.5). The verifier decodes the resulting MIB and checks all 848 jumps, 138 calls, 471 local transfers, 47 returns and 86 unconditional decodes.
4. CALLOC4 interleaves eight columns per bit. Even and odd addresses use adjacent word lines. The testbench independently reverses this mapping for all 65,600 cells and compares the [synchronous ROM](../cpus/cvax/cvax_store.v) against U41 at every microaddress.

The ROM samples the microaddress on a rising edge. Addresses 000–61F and 7E0–7FF select physical words.
The gap 620–7DF returns zero per §8. Ten spare implemented words are zero-filled by local convention.
POWERUP is at 000, SPEC.SH.LIT at 080, and IE.IID.STALL at 7FE.

## CVAX tests

| Command | Inputs | What it verifies |
|---|---|---|
| `make cvax-seq-test` | Public sources | Microsequencer, operand dispatch, watch and NVRAM simulation, CPU and board lint |
| `make cvax-reference-test` | Assembled CVAX control store and generated KA750 test image | Replay checked KA750 arithmetic results on CVAX |
| `make cvax-cpu-test` | Assembled control store | The preceding tests, control store readback and [directed CPU programs](../tests/cvax_instruction_tb.v) |
| `make vaxstation-3100-m30-powerup` | Control store and KA42-A ROM | Cold boot to 20040E23 and 15 shorter reset cases |
| `make vaxstation-3100-m30-mmu-test` | Same images | Cold boot through translated execution, split writes, the first protection fault and CHMK return. Trace in `build/cvax/mmu.log` |
| `make vaxstation-3100-m30-fp-test` | Same images | Check floating-point results and loop counts during TEST 9 through LANCE setup. Trace in `build/cvax/fp.log` |
| `make vaxstation-3100-m30-lan-test` | Same images | Cold boot through queue interlocks, absent CFPA fault handler, station address ROM and LANCE register setup. Trace in `build/cvax/lan.log` |
| `make vaxstation-3100-m30-menu-test` | Same images | Cold boot to the language prompt. Check title and menu pixels and save `build/cvax/console.bmp` |
| `make vaxstation-3100-m30-console-test` | Same images | Select English through the DZ keyboard port and check the console prompt |
| `make vaxstation-3100-m30-loader-test` | Also RZ/RZ and NetBSD boot media | Check block zero, loader banner pixels, keyboard input and 100 Hz interrupts |
| `make vaxstation-3100-m30-kernel-test` | Same SCSI images | Run from reset through the kernel's EMUL at 800AD093 |
| `make vaxstation-3100-m30-serial-test` | Same SCSI images | Boot over DZ line 3 through NetBSD SCSI controller discovery |
| `make vaxstation-3100-m30-installer-test` | Same SCSI images | Mount md0a, enter user mode and select English in sysinst |
| `make vaxstation-3100-m30-gpx-test` | Control store, KA42-A, RZ/RZ and 8PLN ROMs | Check GPX at power-up, standalone TEST 4 and TEST 50 |

The [VAXstation console test list](https://www.vaxarchive.org/hardware/vs3100/index.html)
identifies TEST B as memory, TEST A as memory management, TEST 9 as floating point
and TEST 0 as the system exerciser. The MMU and LAN tests follow the ROM's power-up path.
The SCSI boot tests also issue console commands. CVAX tests do not use
the VAX-11/750 TU58 diagnostic supervisor.
The MMU target stops at 80000786 after returning from CHMK, partway through
the ROM test. It checks the return path through the handler at 80000788.
The checked run reaches this point after 174,487,856 retired microinstructions,
52,420,701 VAX instructions issued and 268 page-table reads. A passing target
does not certify the entire DEC test. The [KA750 diagnostic
inventory](../mister/README.md#current-cpu-diagnostics-over-ssh) lists EVKAB
and EVKAE on cartridges 7 and 8. Running these programs on CVAX would require
a suitable loader and verification of their hardware dependencies.

### Comparing CVAX with KA750

The [decoder sweep](../tests/cvax_opcode_tb.sv) starts with the same 248
single-byte opcodes as the KA750 sweep and adds 24 FD-prefixed G-floating
encodings. It follows operand dispatch with register-deferred operands and
probes 2,453 first-operand memory modes. The expected classification is
251 direct dispatches and 21 guest emulation assists.
The sweep also checks that remaining FD encodings, including MOVO,
and all FF encodings dispatch to the reserved-instruction fault before
operand evaluation.
The [instruction bench](../tests/cvax_instruction_tb.v) checks the saved
PC and SCB vector for MOVO, BUGW and BUGL. VMS reaches MOVO during
startup. During shutdown, OPCCRASH uses BUGW with message 0474.
The [VAX Architecture Reference Manual](https://bitsavers.trailing-edge.com/pdf/dec/_Books/_Digital_Press/Leonard_VAX_Architecture_Reference_Manual_1987.pdf#page=111)
specifies that BUGW and BUGL fault so the operating system can interpret
the message. The decoder consumes only the two opcode bytes and dispatches
to RSRV.INST.FLT at microaddress 282. The saved PC points at the FF prefix.
Dispatch coverage alone does not establish instruction accuracy.

For execution checks, `make cvax-reference-test` runs the KA750
[arithmetic bench](../tests/arithmetic_tb.sv) with its own generated
control-store image. Only cases that pass the bench's independent result
and flag checks are exported to `build/cvax/reference.vec`. The
[CVAX bench](../tests/cvax_reference_tb.sv) executes the same bytes with
the same source registers, incoming NZVC and data. It compares the next
PC, R2, R3, memory and NZVC, and checks the bytes read and written.
Its 526 cases cover 43 opcodes across ADD, SUB, MUL, DIV, BIS, BIC, XOR,
INC, DEC, ADWC, SBWC, CMP, BIT and conditional branches.

The same target replays 43 checked KA750 EMODF/D and POLYF/D cases
in the [CVAX floating-point instruction bench](../tests/cvax_fp_reference_tb.sv).
It compares the next PC, NZVC, split destinations and polynomial result
registers, including the coefficient pointer. The two processors use
different bus cycles and microcode, so these comparisons occur at
instruction boundaries.

A separate arithmetic comparison uses the FP750 add/subtract and
multiply/divide benches. Their exact integer models check the FP750
before the CVAX accelerator replays the same 8,632 F/D input pairs
and checks the rounded results or exception codes with FU enabled.
G format has no equivalent in these KA750 tests. The CVAX bench
includes independent D/G vectors checked against SIMH.

For a larger D/G comparison, use the SIMH MicroVAX executable with its
G-floating support. After preparing the CVAX store, run
`make cvax-simh-test SIMH_VAX=/path/to/vax`. The
[generator](../tools/cvax_fp_vectors.py) single-steps 640 deterministic
EMODD/G and degree-one POLYD/G cases in SIMH without a guest disk.
CVAX executes the corresponding instructions with stalled transfers,
rotating the EMOD destinations between registers and memory. The bench
checks both result words, the integer destination, NZVC and the final PC.
The default tests do not require this extra simulator.

For CPU-specific bus and exception checks, both suites include the same
[ADAWI](../tests/vax_adawi.svh) and [INDEX](../tests/vax_index.svh)
inputs. CVAX checks both word lanes under stalls, lock continuity and
odd-address fault entry. INDEX checks register and memory writeback,
signed bounds, autoincrement, literals and the saved next PC and parameter
7 on range traps. The CVAX bench also checks integer divide-by-zero trap
frames and the faulting PC for BPT and XFC. Add new shared inputs to both
benches before relying on OS boot progress as evidence.

## POWERUP execution

Run `make cvax-seq-test` for firmware-independent sequencer simulation and lint.
For the integration test, build the physical control store as above and place
`ka42a_orig.bin` in `build/ka42a/`, or fetch the pinned SIMH copy once.

```sh
python3 -B tools/check_ka42a.py --fetch
make vaxstation-3100-m30-powerup
```

The target verifies the control store and original ROM, runs the RTL tests and records
the cold-start trace in `build/cvax/powerup.log`. The [sequencer](../cpus/cvax/cvax_useq.v)
implements the §7 microaddress mux, circular eight-entry stack, stall and trap retry.
Case inputs are ORed into address bits 3–1. Trap priority and UTEST generation belong
to the requesting units. The testbench separately exercises these sequencer inputs.

The [POWERUP core](../cpus/cvax/cvax_powerup.v) executes the real control words in one
clock per unstalled microinstruction. The [partial I-box](../cpus/cvax/cvax_ibox.v)
dispatches specifier and execution routines, including indexed word reads. The testbench
supplies six ROM or RAM bytes at the current PC
and can withhold them to exercise the empty-queue dispatch. The cold reset model
initializes PC, PSL, SP, ISP and MAPEN to zero. The test also seeds all 16 combinations
of the old MAPEN and PSL mode bits to check the saved console state.

| Cold-start milestone | Observed result |
|---|---|
| First DEC.NEXT at 182 after 25 microinstructions | PC and VIBA 20040000, PSL 041F0000, SAVPSL 00000300, MAPEN clear |
| Fetch delayed | IE.IID.STALL at 7FE retries without advancing PC |
| Firmware bytes 31 C8 00 | BRX at 192 adds the signed displacement to 20040003 and loads 200400CB |
| MFPR SAVPSL at 200400CB | Literal 2B and absolute destination dispatch through 080 and 092. MFPR.43 at 04F copies SAVPSL to SC. Write at 00C sends 00000300 to HLTCOD at 20080000 |
| CMPZV and BEQL | Read HLTCOD, compare bits 8–12 with 3 and branch via microtrap 100 to 200400E0. FIELD.1 needs the previous shift count |
| MOVL, MTPR and MCOML | Replace HLTCOD with 041F0300, clear P1LR, request translation buffer invalidation and write FFFFFF0F to the LED register |
| Serial initialization | Clear DZ, execute ten SOBGTR iterations, test CLR, enable scanning and copy 1C18, 1CD9, 171A, 1C1B from ROM 2004255A–20042561 to the line parameter register |
| Monochrome cursor | MOVW writes C008 to the command latch at 200F0000 |
| I/O initialization | Issue ICCS and two CADR writes, clear 20084000 and the interrupt mask, then assert I/O reset |
| BICW2 at 2004014F | Read and modify NVRAM at 200B003C, 200B0038 and 200B00A4. Store FF in slots 18 and 19 (decimal) |
| Timer and configuration | Clear 2008001E and poll through 51 ms. Read 0F53 from 20020000 for the diskless 16 MiB monochrome configuration |
| Alignment tests | Check nine word and longword placements across the first eight bytes of each of 737 pages starting at 00FA3E00 |
| Memory fill at 200403F5 | Write AAAAAAAA to 94,336 consecutive longwords through 00FFFFFC |
| CMPL (R2),(R2) at 20040408 | Perform two independent reads. Check the full sequence of forward and reverse pattern tests |
| Serial and video diagnostics | Observe 1,124 transmit and 68 receive interrupts, 1,192 REI entries and 375,953 video RAM writes |
| After ACBB at the end of the bounded run | PC 20040E23, 15,160,124 steps, 3,189,808 instructions issued and 2,164,208 data transfers |

The Verilator regression checks the initial bus sequence, alignment reads and memory patterns.
Icarus independently tests deferred compares with unequal operands, bus waits and signed multiply.
All 16 reset cases run through the NVRAM writes and timer clear. The test checks the
first HLTCOD write against the saved state for each case before firmware overwrites it.

The [board decoder](../models/ka42a/ka42a_io.v) follows the SIMH
[KA420 memory map](https://github.com/simh/simh/blob/76ffa0377bad16046f6d5e45027587b31e3f873a/VAX/vax420_sysdev.c),
with cache control at 20084000. The DZ shares a 64-word receive silo across four
lines. Maintenance loopback preserves character order and line numbers.
When the silo fills, the receiver holds the next character and marks it
with overrun if another arrives before space opens. The host interface
uses backpressure. Transmitter timing is still simplified. The [DC503 cursor test](ka42-disk.md#mono-and-test-f) samples both planes and regions at frame boundaries. The model raises a periodic
video interrupt and provides 256 KiB of video RAM in the testbench. I/O reset is observed as a strobe with no peripheral reset sequencing.
The testbench provides ROM and byte-addressable main memory. The diagnostic counter at 2008001E
loads immediately on write and advances once per millisecond. The 100 Hz
clock interrupt has its own divider.
The parity enable at 20080014 and the force bit at 20084000 support
diagnostic injection. The model remembers bad lanes in one physical
longword at a time. It does not store per-byte parity for all DRAM.
A checked read takes the CVAX bus-error microtrap, records MSER bits 6
and 5 and enters the SCB machine-check handler. A normal write repairs
the affected lanes. Writing MSER clears the error latch.

The [watch chip](../devices/watch/ka42_watch.v) maps 256 byte slots to bits 9–2
of longwords at 200B0000–200B03FF. Slots 0–13 hold the clock and control registers.
The other 242 bytes start at zero or load from an optional `NVR_IMAGE` hex file.
They survive CPU reset. On MiSTer a [separate battery image](ka42-disk.md#persistent-settings-and-unattended-boot)
can retain them across core loads. The watch supports BCD, binary, 12/24-hour
modes and calendar rollover. Without a valid host seed it starts at 1 January
1982. Periodic and alarm interrupts remain open.

For a longer exploratory cold start, run
`make vaxstation-3100-m30-powerup CVAX_STEPS=200000000`. This reports the stop
reason and skips the remaining reset tests. Reaching a later PC does not establish
that all diagnostics passed. The video interrupt poll at 20043535 times out
waiting for a second request and the ROM continues. The firmware runs relocated
code at 00FFF600, enables MAPEN and jumps to 8000001E. The first system PTE
at 00001A00 maps that PC to 0000021E. The ROM checks modified bits, including
longwords straddling two pages, then tests protection. The first denied read
is TSTL (R7) at 800005D6, with PTE 8000001F at physical 00001A78.

The CPU keeps two system and two process translations. DEC's MM.TBM
and MM.M0 microcode read page tables, update the modified bit and retry the
original request. The prefetch model preserves a six-byte window across MAPEN
and discards it on a branch. Split data transfers check both pages and issue
byte accesses. Directed tests cover system and P0 walks, stalls, discontiguous
frames, read-only protection on the second page and instruction refill during
a split compare. A specifier or immediate operand can also span discontiguous
instruction pages. The CPU preserves the first page's bytes, translates the
following page and combines both parts before advancing the PC. The test
exercises all five splits of a six-byte PC-relative fetch.

For denied data references the CPU enters MM.ACV.TNV, rolls back
auto-increment and auto-decrement using the six-entry register modification
log, and delivers the fault through SCB offsets 20 or 24 (hex). The directed
tests check the saved PSL, original PC, faulting address and read/write indicator.
The CHMK, CHME, CHMS and CHMU tests check the vector, sign-extended argument
and return PC when called from kernel mode. A separate
reserved-instruction test checks the fault PC. The translation buffer stores
the protection field so REI mode changes take effect on hits. Directed checks
exercise read and write permissions for all 16 protection codes in all four
modes, plus PROBER, PROBEW and region-length errors. NetBSD initially
sets P1LR to 0x200000 pages. That extra length bit makes the entire P1
region inaccessible. A regression checks that an access at 7FFFFFFD
takes a length fault without reading a stale page-table entry.
Split operands use RTL
preflight checks in place of the full MM.CPB sequence. A kernel stack failure
during exception entry invokes IE.KSNV through SCB offset 08 and switches to the
interrupt stack. A second stack failure still stops the simulation.

An instruction-fetch fault saves the opcode PC and the address of the
faulting page reference. The MOVC3 test forces a translation fault on
the source, checks the first-part-done flag in the saved PSL, supplies a
valid page and executes ADDL2 and REI in a short handler. It verifies
that the microcode restarts through FPD and copies the longword once.

The direct CPU tests also cover TBCHK hit and miss without a fill, CALLS and
CALLG frames, RET, and a failed worst-case stack probe followed by a successful
probe for the exact frame size. CMPC3 and CMPC5 execute the CVAX
string comparison microcode. Tests check fill bytes, signed and unsigned
comparisons, remaining lengths and addresses.

The emulation tests check the stack frame delivered through SCB offset C8
for the packed decimal, conversion, CRC, EDITPC, MATCHC, MOVTC and MOVTUC
instructions listed in DEC's EMULAT microcode. Six-operand instructions
use W0, W2, W4, SC, W3 and W1 in that order. The guest supplies the
handler that performs the operation. The CPU tests stop at handler entry.

The four interlocked queue instructions now use the DEC queue microcode.
The bus asserts `mem_lock` from the header read through acceptance of the
write-unlock. Directed tests exercise stalls, busy headers, empty queues and
both ends of a queue. Any DMA arbiter must respect this signal.

The default CPU enables the functional CFPA in `cpus/cvax/cvax_cfpa.v`.
The DEC specifier flows supply VAX word-order operands and stall at the
first FPA.DATA read until the accelerator completes. F, D and G operations
include moves, negation, test, compare, integer and format conversions,
addition, subtraction, multiplication, division and ACB. The G prefix
uses a separate decode step so a long displacement still fits the fetch
window. CVTGF and CVTFG use two operands. The decoder handles these
conversions before grouping G instructions by the low five opcode bits.
Otherwise CVTGF inherits the single-operand count of TSTG.

This surfaced in the OpenVMS VAX 7.3 startup probe on MiSTer. With
`SET HALT 3` the console reported `?06 HLT INST` with PC 80AEC048.
The access violation frame pointed to 80C62867, the destination byte
of `CVTGF #0,(SP)`. Decoding that byte as CVTLD caused a read at
FFFFFFFC. The early exception handler halted the CPU, and `SET HALT 2`
repeated the boot. The CPU regression checks the stack write, the next
PC and both directions of register conversion.

With the fix, GPX simulation and the serial console on MiSTer both
reached the VAX 7.3 standalone BACKUP date prompt. On MiSTer,
the verified image restore from write-protected DKA0 to a blank
1 GiB DKA100 completed and the second stage booted from DKA100.
After installation, VMS 7.3 reached system startup on the monochrome
console with software library disc 1 attached to DKA0. The standalone
kit identifies itself as X7G7. Warnings about mapping
SYSDUMP.DMP and PAGEFILE.SYS on the distribution disk appeared on
both successful boots as well as the earlier failed one.

The serial/monochrome build of `b4d8b1c` used 28,653 ALMs and 329 RAM
blocks with minimum reported slack +0.249 ns. GPX with seed 2 used
33,679 ALMs and 460 RAM blocks with +0.253 ns. Seed 1 missed HDMI
setup timing by 0.116 ns. The GPX hardware boot of 7.3 is pending.

The arithmetic unit rounds nearest with ties away from zero.
It handles reserved operands, floating overflow, division by zero and
PSL.FU-controlled underflow through the microcode fault entries.
EMODF and EMODD extend the first operand by a byte. EMODG uses the
upper eleven bits of its extension word. The accelerator retains a
32-bit product for F and a 64-bit product for D/G, then splits the
integer and fractional destinations. POLYF/D/G use the DEC coefficient
loop with a guarded multiply-add and per-term rounding. The order of
masking and normalization follows the
[SIMH arithmetic reference](https://github.com/simh/simh/blob/master/VAX/vax_fpa.c#L1492-L1595).
The instruction bench checks stalled D/G transfers, both words of the
fraction, reserved operands and degrees above 31.

`make cvax-seq-test` includes ROM-independent arithmetic vectors.
`make cvax-cpu-test` also checks register pairs, short literals, branch
decisions, saved PC and PSL, fault codes and destination preservation.
An interrupt regression rejects a text PTE, then takes a clock interrupt
before the fetch retries. The interrupt stack must translate independently.
Otherwise a stale denial can stop the first PSL push at microaddress 2D5.

With the accelerator enabled the KA42-A V1.3 ROM now reports
`B...A...9...` for memory, memory management and floating point.
The bench checks the return status from the memory test, execution
through the last TSTF at 2004E9CB and the absence of a reserved
instruction fault at 2004CCE8. The board test with a disk and battery
image also checks the three pass marks on the console.

The interval timer test at 20043907 enables 100 Hz interrupts and runs
31 delay loops before accepting counts from two through nine. In the
direct-memory bench those loops took 139,106 cycles (about 13.9 ms).
The observed count was one, so the ROM reported `8?.. 0000.0002`.
The count depends on the phase of the clock and the duration of the loop.
This bench bypasses the MiSTer memory controller. For the board result
and regression command see [TEST 8 on KA42-A](ka42-disk.md#interval-timer-and-instruction-fetch).

The LAN regression explicitly sets CFPA=0. F, D and G opcodes then
dispatch to 282 before operand evaluation (CVAX design specification,
IPLA bit 22). MOVF at 2004CD5B invokes the handler at 2004CCE8.

The station address ROM at 20090000 exposes six configurable MAC bytes
(default locally administered 02-00-00-00-42-01) and a two-byte checksum.
The LAN test stops before the INIT command at 20044E35, LED 6E. It checks
that the firmware read the ROM and programmed the LANCE initialization
block address 010200. The LANCE fetches the initialization block and descriptor rings through
a separate DMA port. The testbench gives the CPU priority on data accesses
and blocks DMA while the CPU holds a queue interlock.

The 32 MiB firmware test uses both DMA banks. A fixed lower or upper
bank fails TEST 1 with `00C0 0000.1004`. The V1.3 console sets and
clears PAR_CTL bit 24 using longwords at 20080014 hex. OpenVMS V7.3
also accesses the high byte at 20080017 hex. The MiSTer RAM regression
checks that byte access preserves parity control in the low byte and
that the same 24-bit LANCE pointer can fetch two distinct station
addresses. The 32 MiB ROM simulation now clears TEST 1.

On MiSTer the LANCE retains the bus after three accepted DMA words.
Two-word polls of unowned descriptors leave the CPU running. Long
bursts yield at the 64-word counter wrap. The watch and interval timer
continue advancing during a CPU hold. The board regression adds six
cycles to DDR reads during TEST 1. Without burst arbitration this
reproduced the physical board's `0D00.2004` transmit timeout.

Both internal and transceiver loopback return
single-buffer frames locally. They use the station, broadcast, multicast
and promiscuous filters before taking a receive descriptor. In loopback
with DTCR set, the sender supplies the FCS. A bad CRC sets ERR, FRAM
and CRC on the receive descriptor. An unavailable receive descriptor
sets MISS while transmit completes. A transmit start without ENP reports
BUFF and UFLO and stops the transmitter. The public test stalls DMA and
checks ownership, payload, FCS, error status and interrupts. In normal mode, the LANCE can exchange frames
with a [private TAP](ka42-disk.md#isolated-ethernet) on MiSTer. The test
checks minimum-length padding, bad FCS rejection and transfer of a complete
broadcast frame including FCS into guest memory. Descriptor chaining and
full AM7990 error reporting remain open.

The menu test runs 480 million cycles with initially empty NVRAM. The ROM
draws the language menu at LED 77 after listing its diagnostic codes.
The menu and console prompt move one text row per diagnostic message.
The bench reads the visible 1024 by 864 region from the 2048-line circular
framebuffer at the current display origin. It checks weighted byte sums over
the title and menu, excluding the blinking cursor, and writes a one-bit BMP.
Add `CVAX_FRAME=1` to an exploratory run to save the same view at the stop.
The DZ accepts external bytes through a valid/accept handshake. The console
test sends LK201 3 and Return with an all-keys-up event after each key,
starting at cycle 480 million. At 490 million cycles it checks the pixels of
the `>>>` prompt and writes the resulting screen to the same BMP file.

## SCSI boot from reset

After preparing the control store and original console firmware, run

```sh
python3 -B tools/check_ka42a.py --rzrz --fetch
python3 -B tools/check_ka42a.py --bootfs --fetch
make vaxstation-3100-m30-loader-test
make vaxstation-3100-m30-kernel-test
make vaxstation-3100-m30-serial-test
make vaxstation-3100-m30-installer-test
```

The helper checks locally recorded SHA-256 digests before using either input.
It keeps the bootstrap and boot.vax from the [NetBSD 9.5 installation image](https://cdn.netbsd.org/pub/NetBSD/NetBSD-9.5/vax/installation/bootfs/boot.fs)
in place. It adds [USTAR volume metadata](https://github.com/NetBSD/src/blob/netbsd-9/sys/lib/libsa/ustarfs.c)
and expands netbsd.gz into a single 4 MiB disk, `build/ka42a/ka42.fs`.
No guest code is patched. The disk and ROMs stay outside Git.

The RTL models the RZ/RZ ROM in option slot zero, two NCR5380 register
banks and a shared 128 KiB DMA buffer. Initiator DMA mode can be set
when either a target or the controller itself asserts BSY. The RZ/RZ
power-up checks exercise both the free bus and locally driven BSY on
each controller. Controller A supports [two disks](ka42-disk.md) at IDs 0 and 1
with independent write protection. The default installer test
uses only a read-only disk at ID 0. The bench supplies sectors through the disk byte interface.

### SCSI selection and VAX/VMS

During arbitration the initiator can drive SEL and both IDs before it
asserts ATN. The target samples ATN once the initiator releases BSY and
waits for SEL to drop before requesting a byte. This lets the VAX/VMS
driver send an IDENTIFY message before the command.

Both disks report a SCSI-1 direct-access device with a 36-byte Common
Command Set INQUIRY response. Byte 3 is 1 (CCS). With that byte zero,
VAX/VMS 5.5-2 repeatedly requested INQUIRY despite successful DMA and
GOOD status. With CCS selected, the same read-only image proceeded to
TEST UNIT READY, MODE SENSE and READ(6) using the native VMS driver.
The vendor and product strings are unchanged.

MODE SENSE(6) reports the error recovery, disconnect/reconnect,
format and rigid disk geometry pages. The virtual geometry is 8 heads
and 32 sectors per track. READ CAPACITY gives the exact last sector.
On a DATA OUT to STATUS transition, a prefetched byte advances the
host DMA registers without writing another byte to the target.
Stand-alone BACKUP programs 514 bytes for a single 512-byte WRITE(6)
and checks for a residual count of one.

The installer also exercises a BBCC whose branch displacement is on
a missing page. The CPU must preserve the original opcode address
during LOAD.ID so VMS can restart the instruction after paging in the
displacement. The instruction bench checks this without VMS media.

To reproduce the first interactive prompt with a private raw VAX/VMS
5.5-2 installation disk, provide the KA42-A and RZ/RZ firmware as for
the NetBSD tests and run

```sh
make vaxstation-3100-m30-vms-test CVAX_RO_DISK=/path/to/vms55-2.img
```

The test boots the image read-only at DKA0. It checks the version banner,
the date and time request on DZ line 3 and a clean simulation limit.
See `build/cvax/vms.txt` for the console and `build/cvax/vms.log` for the
bus trace. The test does not enter a date or install the system.

The [SCSI bench](../tests/ka42_scsi_tb.v) in `make cvax-seq-test` checks
the arbitration sequence, message phase, DMA count and address, INQUIRY
data, status and command completion without private images.

### Model 30 caches

The [CVAX primary cache](../cpus/cvax/cvax_cache.v) on the MiSTer
machine path has 1 KiB of unified instruction and data storage. It uses
two ways of 64 quadwords indexed by physical address bits 8–3. CADR
controls the ways and streams independently. Normal writes to CADR
flush both ways, even when the value is unchanged. Bits 3–2 read as 11.
MSER bit 7 reports a miss following the
[CVAX CPU Engineering Specification](https://simh.trailing-edge.com/semi/docs/cvaxspec.txt)
§2.8.3. The earlier design specification describes the opposite polarity.

Instruction hits refill the two-word fetch window. Data hits bypass the
board cache and DDR bridge. A data miss can fill from either an aligned
secondary-cache hit or a DDR beat. A pseudorandom generator selects the
replacement way. CPU stores write through and update resident byte lanes
without allocating. DMA writes invalidate matching entries. Interlocked
reads and transfers spanning two lines bypass the primary cache.

DEC specifies **32 KiB of board-level backup cache** for the 90 ns KA42-AA
in the VAXstation 3100 Model 30 Desktop-VMS Basic System Guide and the
[owner’s manual, page 176](https://www.manualslib.com/manual/1427108/Dec-Vaxstation-3100.html?page=176).
The model follows that specification. It exposes secondary cache data at
10000000 and the corresponding tags at 10010000. The cache fills both halves
of a line on an aligned CPU data read. The ROM can disable it, write RAM
and inspect the retained data. DMA stores invalidate affected entries.

The separate 64 KiB direct-mapped buffer in the MiSTer DDR bridge accelerates
access to physical RAM beats, including instruction fetches. CPU and DMA stores
invalidate that buffer even in bypass mode. ROM, video and device accesses
bypass these caches. The direct-memory bench omits the primary cache
and DDR bridge.

`make cvax-seq-test` checks both ways, byte lanes, DMA invalidation,
stream selection and parity injection. `make ka42a-mister-test` runs a
small ROM program before the firmware test. It checks MSER after hits
and misses, verifies write-through against DDR, rewrites CADR and
executes a RAM loop larger than the fetch window.

The cache checks tag and byte parity and routes demand-read parity
faults to the machine-check handler. Exact bus timing, the diagnostic
MOVQ write-allocation sequence and full prefetch and DMA parity reporting
remain open.

### NetBSD loader and kernel

The loader and kernel tests select English and type `B DKA0` using LK201 scan codes. The
kernel test observed 4,145,664 bytes transferred and reached 800AD098
with translation still off after 374,948,608 cycles. Both runs save
`build/cvax/console.bmp`. The kernel test stops before console initialization.
This [INSTALL configuration](https://github.com/NetBSD/src/blob/netbsd-9/sys/arch/vax/conf/INSTALL)
has an 8×16 font. In a longer replay the [monochrome driver](https://github.com/NetBSD/src/blob/netbsd-9/sys/arch/vax/vsa/smg.c#L595-L606)
failed to find its required 8×15 font, then faulted displaying the error.
The serial test straps the console to DZ line 3 and sends `B DKA0` at
the firmware prompt. It checks both kernel SCSI probes and saves the
transcript to `build/cvax/serial-console.txt`.

The installer test starts independently from reset. It watches for the
kernel to mount md0a and the CPU to execute in user mode. When sysinst
finishes drawing the language dialog, the bench sends one carriage
return to accept English. It checks for the `Utility menu` entry on the
resulting screen and stops before selecting an installation destination.
The verified run took 728,315,802 testbench steps and issued 132,210,992
VAX instructions. It read 17,928,851 page-table entries. The run used
the original KA42-A V1.3 and RZ/RZ ROMs and the unmodified INSTALL
kernel. No saved CPU or RAM state was loaded.

The test saves the serial byte stream, including VT100 escape sequences,
in `build/cvax/installer-console.txt` and the bus trace in
`build/cvax/installer.log`. Use the serial transcript to inspect the menus.
The disk holds the boot programs and kernel. The installer runs from
its embedded RAM disk and does not need to write to the SCSI target.

For a monochrome kernel with the required font, use the GENERIC image.
It needs a separate root filesystem. The optional LK201 model supplies
identification and command responses on DZ line 0.

```sh
python3 -B tools/check_ka42a.py --generic --fetch
make ka42a-powerup CVAX_DISK=build/ka42a/generic.fs CVAX_STEPS=750000000 CVAX_KEYBOARD=1 CVAX_FRAME=1
```

CPU coverage is limited to the operand forms and operations exercised here.
Full prefetch, translation, cache timing, full exception coverage and native workstation video output
remain open. The SIMH results below are separate.

The [research inventory](cvax-references.tsv) records SHA-256, size and source URL for the archived references and firmware.

## Boards and firmware

| Target | Firmware | Hardware evidence |
|---|---|---|
| KA42-A, M30/M40 | ka42a_orig.bin, 256 KiB, V1.3 | [Maintenance guide](https://bitsavers.trailing-edge.com/pdf/dec/vax/3100/EK-285AA-MG-001_Vaxstation_3100_Maintenance_Guide_198902.pdf) and [MP02793 service prints](https://bitsavers.trailing-edge.com/pdf/dec/vax/3100/MP02793_PV3100_Jan89.pdf). Complete circuit coverage unverified |
| KA42-B, M38/M48 | ka42b_orig.bin, 256 KiB, V1.5 | [NetBSD model comparison](https://www.netbsd.org/docs/Hardware/Machines/DEC/vax/full.html) and [SIMH board logic](https://github.com/simh/simh/blob/76ffa0377bad16046f6d5e45027587b31e3f873a/VAX/vax420_sysdev.c) |
| KA655, MicroVAX 3800/3900 | ka655_orig.bin, 128 KiB | [CPU technical manual](https://bitsavers.trailing-edge.com/pdf/dec/vax/655/EK-KA655-TM-001_KA655_CPU_Module_Technical_Manual_Jan89.pdf) covers CFPA, both caches, memory controller, system support and Q-bus. [Maintenance manual](https://bitsavers.trailing-edge.com/pdf/dec/vax/655/EK-306A-MG-001_655Mnt_Mar89.pdf) |

Each patched KA42 image differs by three bytes and ignores 8-plane graphics test failures. KA655X differs by 796 bytes and changes diagnostics and memory limits. The manifest also lists storage and graphics option firmware. Only KA42-A was exercised.

[CVAX-60](https://simh.trailing-edge.com/semi/cvax.html) was an optical shrink. Model 38/48 and KA655 are natural follow-ons. Earlier KA650 systems and VAX 6200 also use CVAX, with different boards and buses. Model 76 uses Rigel.

## Reference run

Use a video-enabled SIMH vaxstation3100m30. From the directory containing ka42a_orig.bin, pass [console.ini](../models/ka42a/reference/console.ini) as the simulator argument. The test used SDL2 software video and the original ROM loaded explicitly. No disks are attached. SIMH executes VAX instructions independently of the DEC microcode.

## Observed Model 30 result

On Apple Silicon, SIMH at 76ffa037 with SDL 2.32.10 reached KA42-A V1.3 keyboard language selection after a 100 million instruction run with 16 MiB. The original ROM flagged tests F, E, D, C, B, 8, 5 and 1. This was a diskless startup with no saved NVRAM. The host build needed Clang -fwrapv on vax_fpa.c to get past a stall in op_cvtifdg. Interactive input, the alignment test and an OS desktop remain unverified.
