# Original RDM TU58 boot

`python3 scripts/run_rdm_tu58.py --fetch` runs the unchanged RDM ROM on the
corrected 8085 RTL, enters the local console with Ctrl/D and submits `TE/C`.
The cartridge is the hash-pinned BE-S029O-DE image in `firmware/media.json`.
Fetch media first with `python3 scripts/inspect_media.py --fetch` if absent.

The RDM Mini Reference Guide describes `TE/C` as loading the diagnostic monitor
and entering its command mode. ECKAA's original V08.07 listing describes the
RDM linkage and TE/C entry convention; the preserved executable is V08.05,
so its executable addresses and bytes come from the cartridge, not that listing.

Sources:

- [KC750 RDM Mini Reference Guide](https://manx-docs.org/collections/hcps/kc750rm2.pdf), command reference and state diagram.
- [ECKAA V08.07 listing](https://bitsavers.trailing-edge.com/pdf/dec/vax/microfiche/750/ECKAA-8.7__VAX_11-750__UDIAG_MONITOR__EP-ECKAA-DL-8.7__JUL_1986_bw.pdf), monitor operation and RDM service linkage.
- [DEC TU58 User Guide EK-0TU58-UG-004](https://manualzz.com/doc/68153626/digital-equipment-tu58-dectape-ii-user-manual), chapter 3, packet formats, initialization, checksums and MRSP. [Original PDF](https://www.filibeto.org/dec/hardware/EK-0TU58-UG-004.pdf).
- [Preserved RDM firmware](http://www.datormuseum.se/computers/digital-equipment-corporation/vax-11-750.html).

## Peripheral and verification boundary

`tests/ka750/support/tu58_drive.v` is a read-only, behavioral character peripheral
for simulation. It implements break/two-INIT/CONTINUE initialization, command
checksums, up-to-128-byte read packets, end packets, 512-byte and special
128-byte addressing, XOFF/CONTINUE/XON and per-byte MRSP credit. Checksums sum
little-endian word pairs with end-around carry, including header bytes and a
zero high byte for an odd final payload byte. Drive zero mounts the original
cartridge; drive one reports no cartridge. Writes report write protection.
Malformed host packets fail the regression rather than silently continuing.
This is a strict verification peer, not a complete TU58 controller firmware
replacement: bootstrap flag handling, writable cartridges, media mechanics,
continuous power-up INITs and full error recovery are not implemented.

Character spacing and initial operation latency are simulation parameters,
not calibrated physical transport timing. The delay before a reply allows
asynchronous transmit completion and the firmware callback to finish before
receive processing. There are no firmware-address checks or memory writes in
the peripheral. The CPU alone performs RT-11 lookup, loads RAM and enters ECKAA.

The new fixture separates TU58 receive onto RST7.5 and transmit onto RST6.5;
both vectors enter the ROM's 16C5 handler, which clears the edge latch with SIM.
This is supported by ROM behavior; the missing L0006 board schematic prevents
claiming verified physical pin routing. The earlier console-only fixture had
combined the two events onto RST6.5, which was sufficient without tape traffic.

The fixture uses the existing four 8251 register interfaces and Local panel
contacts. `support/rdm_dpm_board.v` connects the byte bus to the existing
clock/address, diagnostic-store, control-file and WBUS register models and the
actual Comet DPM RTL. ECKAA performs its native initialization through those
interfaces. DPM B/M clock activity is required before the prompt can pass.
The dedicated board regression checks F804/F805 address driving and all four
F827 clock readback combinations. The CLK_CTRL0/1 bits occupy bits 7/6
respectively (ECKAA register definitions, PDF pp.39–42; DPM17 clock controls).
The readback uses the stopped-clock sense of the effective SAC controls,
including CF STOP, as required by ECKAA BURST_CLOCK (PDF p.196).

The adapter follows the existing `dpm_clock_bridge_tb` shared-bus wiring and
DCS physical-bit mapper (ECKAA PDF pp.65–66 and tape V08.05). It retains those
models' documented functional RDM timing limits. ROM/RAM are behavioral;
MIC, UBI, FPA, CMI and breakpoint/trap sources are absent or tied idle. No VAX
base-ROM execution is involved in this RDM monitor boot. This
work does not add RDM/TU58 to the MiSTer bitstream or establish that native DPM
diagnostic passes can run without integrating the real DPM RTL.
