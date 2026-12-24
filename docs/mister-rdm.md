# RDM and TU58 in the MiSTer core

The MiSTer boundary includes the corrected 8085, unchanged 8 KiB RDM firmware,
14 KiB RAM, four 8251 register interfaces and a synthesizable read-only TU58
controller. The RDM ROM and RAM use block memory. The mounted 256 KiB
cartridge uses DDR3. The VAX powers up first. With the action switch set to
HALT, wait for `>>>`, mount the DPM cartridge via F12 and press Ctrl+D.
The RDM takes the maintenance bus and receives that byte on its local UART.
Use Panel Reset to start the VAX again. Changing the cartridge while the
VAX owns the console does not hand the bus to the RDM.

`python scripts/check_mister_rdm.py` cold-boots the exact prepared synthesis RTL.
Only HPS/PLL and DDR backing are test stimulus models. It enters Ctrl/D through
the real PS/2 FIFO, sends TE/C, captures the firmware-loaded RAM before ECKAA
executes and checks all 11776 bytes against the pinned DPM cartridge. It then
requires MIC> from the real transmit path, types `DI TE:3 3` through PS/2,
requires an error-free return to MIC> and all six original WH readbacks, and
captures the actual video stream. A second cold boot disables manual WH
capture and requires the monitor's original error 005C in test 03/subtest 01;
timeouts and clock errors do not count as fault detection. The first run also
mounts the MIC tape through the HPS S0 sector interface, checks every cartridge
byte and the displayed label selection, and checks eject/truncated-download
handling. The controller also runs the independent RSP/MRSP packet, checksum,
flow-control, odd-length, addressing and error regressions under Icarus.
Verilator runs the full integration test efficiently; the existing four-state
Icarus CPU/interrupt/UART and native firmware regressions remain independent.

## Documentation checks

- [RDM Mini Reference Guide](https://manx-docs.org/collections/hcps/kc750rm2.pdf):
  Local console, Ctrl/D command entry and TE/C monitor loading.
- [Original ECKAA listing](https://bitsavers.trailing-edge.com/pdf/dec/vax/microfiche/750/ECKAA-8.7__VAX_11-750__UDIAG_MONITOR__EP-ECKAA-DL-8.7__JUL_1986_bw.pdf),
  PDF pp.39–42,46–47,65–66: register addresses/clock readback, monitor linkage
  and physical diagnostic-store bit mapping. Executed bytes are V08.05 from
  the cartridge; V08.07 internal addresses are not substituted.
- [TU58 User Guide EK-0TU58-UG-004](https://manualzz.com/doc/68153626/digital-equipment-tu58-dectape-ii-user-manual),
  chapter 3: break/INIT/CONTINUE, RSP/MRSP, 128-byte data packets, little-endian
  end-around-carry checksums, end packets, special addressing and flow control.
- [KA750 print set](https://pbx.sh/files/comet/MP01024_KA750_Field_Maintenance_Print_Set_Apr85a.pdf),
  DPM01/DPM17: existing shared-WBUS and clock-control boundary. RUN is program
  state, distinct from clock-running detection; see [panel evidence](front-panel.md).
- [Datormuseum firmware source](http://www.datormuseum.se/computers/digital-equipment-corporation/vax-11-750.html):
  pinned ROM image, memory map and accompanying disassembly.

Synchronous block RAM requires a delayed reply to the 8085's one-cycle read
request. The interface remembers that request and replies after its registered
read data is available; it does not wait for bus_rd to remain asserted. UART
receive registers are consumed once, on that reply phase. Separate even/odd
banks support both even and odd two-byte stack writes. The FPGA CPU reset is
synchronous to the core clock; instruction semantics and ROM bytes are unchanged.
RDM storage runs on the existing 25 MHz PLL clock. Display RAM has a core-clock
write port and a 65 MHz pixel-clock read port. TU58 character spacing
is 13021 clocks, approximately 19200 baud with ten framed bits per character;
this internal byte link does not generate physical RS-232 waveforms.

## Cartridges and display

[Twenty preserved images](../firmware/cartridges.json) come from the
[user-referenced software archive](https://iamvirtual.ca/VAX11/VAX-11-software.html).
`python scripts/fetch_cartridges.py --fetch` verifies exact lengths and SHA-256
hashes. The [versioned build-input mirror](https://github.com/m0vse/mister-vax/releases/tag/tu58-media-20261223)
keeps CI independent of the original site's anti-bot page. The ZIP's length and
SHA-256 are pinned in `firmware/cartridge-bundle.json`; its source catalog and
every extracted image must also match the original catalog before use.
They remain downloaded assets rather than committed firmware binaries.
`--seed-primary` supplies the original three media inputs to the existing
inspection tools after that verification.
The catalog preserves the archive descriptions, including differing filename
and caption suffixes. Inclusion is not a claim that all VAX-native media can
boot on the current CPU implementation.

The slot displays the recognized image's ID on a light cartridge label.
An unknown complete raw image gets USER TAPE; an eject leaves the slot dark;
LOADING appears during download. CRC32 selects known labels only; SHA-256 pins
source provenance. The framework does not supply full filenames to the core.
The terminal has selectable 80/132 columns, 24 visible lines, warm continuous paper,
tractor-feed holes and dark output. Native video is 1024x768 at approximately
60 Hz, with a 4:3 aspect ratio. Both modes use the preserved public-domain X11
Fixed 6x13 font; both modes use the same text height and line spacing, with 132 columns using
a narrower horizontal pitch. Existing paper is retained without reflow on
width changes. See [font attribution](../third_party/x11-fixed/NOTICE.md).
The front panel is rendered at 1024x208 with supersampled edges, finer labels
and separate live pointer masks, rather than enlarging its old pixel grid.
See [the video implementation and checks](mister-video.md).
Normal headers, command hints and panel instruction text have been removed.

Complete L0006 schematics remain unavailable. UART routing and maintenance
register timing retain their documented functional reconstruction limits.
CPU-channel forwarding, remote modem, full RDM timer/breakpoint circuitry,
writable cartridges and the VAX TU58 bootstrap path remain further work.
The hardware test guide is [here](mister-rdm-guide.md).

Native diagnostic fixes and their evidence are described in
[the WBUS monitor regression](mister-rdm-wbus.md).


### DDR3 cartridge backing

The removable 256 KiB cartridge occupies byte addresses 0x31c00000–0x31c3ffff,
immediately above the maximum guest RAM range. The core does not allocate
any block RAM for the cartridge image. A one-word cache fetches eight bytes
at a time, and the tape controller waits for a valid cache word before it
emits a data byte. HPS download writes wait for acceptance by the shared DDR
port; the image is mounted only after the complete download is committed.
A small arbiter holds an outstanding read until its response and keeps
blocked commands stable. The included DPM TAP is loaded through the same
interface as any other cartridge.
