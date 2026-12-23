# Original MIC monitor: WBUS Data Integrity

`scripts/check_mister_rdm.py` executes the unchanged RDM ROM and ECKAA V08.05
on the 8085 RTL, loads ECKAB V09.01 from the pinned TU58 cartridge, and types
`DI TE:3 3` through the actual MiSTer keyboard/terminal path. There is no host
pseudo-op interpreter, monitor patch, CPU-state injection or substituted WBUS
response in this test. HPS/PLL and external DDR backing are simulation models.

The regression requires the original test-03 banner and a return to MIC>
without errors. A bounded `DI TE:3 3` range prints `03,` and returns quietly;
it does not print the full-suite END OF PASS message. The regression also
observes all 24 byte reads from F830-F833, requiring
the six words AAAAAAAA, 55555555, 33333333, 0F0F0F0F, 00FF00FF and 0000FFFF.
Each word must use the original maintenance sequence 15, 1D, 15, 05.
The fault run cold-boots the same firmware and disables the manual capture
strobe; only error 005C at test 03/subtest 01, with a zero WH readback, is accepted.
Reports include the successful and failing UART transcripts and RTL bus logs.

## Shared WH register

The former integration gave manual maintenance capture and control-file
capture separate holding registers, then always selected the control-file
copy for F830-F833. The manual test therefore read zero. Both capture orders
now update the same holding register in `rdm_microcycle_control`.
An independent RTL test checks manual-to-CF and CF-to-manual replacement,
byte order, retention with a held strobe, recapture and reset.

Evidence: ECKAA listing PDF pp.39-41 defines one WH register, maintenance bit
3 WB_TO_WH, bit 4 WD_TO_WB and CF bit 4 W_FROM_WBUS. ECKAB listing PDF
pp.67-68 preserves V09.01 test 003, including its six patterns and strobe
sequence. The earlier isolated WBUS fixture retains its own standalone WH;
it is not the selected readback in the integrated system.

The combined capture event is a functional reconstruction. The exact L0006
latch/gate timing remains unverified because its circuit set is unavailable.

## FPGA maintenance-bus recovery

MiSTer's sampled-state VAX oscillator is divided by 16. The unthrottled 8085
previously held some maintenance clock requests for only 16 fast clocks:
one divided-oscillator period. Native traces showed no M-clock edge during
FETCH_0, leaving a DPM output enabled and corrupting the manual WBUS value.

The RDM controller now delays its next CPU read reply for 256 fast clocks
after a maintenance-register write. This is 10.24 microseconds at 25 MHz,
or 16 periods of the divided oscillator. It is a conservative FPGA recovery
budget, not a claimed DEC bus-cycle duration. Firmware bytes, clock-control
values and SAC equations are unchanged; UART writes keep their existing
character timing. The pending-read latch survives these wait states, and UART
read side effects occur only when the reply completes.

The original ECKAA CPU_INIT/FETCH_0 and stepping routines (PDF pp.112-113)
and DC617 SAC reference Table 4 (printed pp.291-293) establish the required
step/stop behavior. Independent memory-controller checks cover a pulse-only
ROM read, delayed reply, exactly one completion and deferred UART consumption.

## Combinational driver startup

The prepared tristate/open-drain macros formerly used explicit Data/Oe event
lists. A driver whose data and disabled enable stayed zero could remain zero
in two-state simulation, falsely grounding WBUS. A minimal ALK probe showed
ALPCTL 364 with output enable zero but a zero output instead of released ones.
This accounted for bits 31-30 failing after the first two fixes.

Preparation now uses `always_comb` for both driver macros. Their truth tables
and output polarity are unchanged. A startup/data/release probe runs in both
Icarus and the full Verilator monitor test. This corrects simulation scheduling;
it does not change a gate-array function or establish new schematic evidence.

## Sources and scope

- [ECKAA listing](https://bitsavers.trailing-edge.com/pdf/dec/vax/microfiche/750/ECKAA-8.7__VAX_11-750__UDIAG_MONITOR__EP-ECKAA-DL-8.7__JUL_1986_bw.pdf)
- [ECKAB listing](https://bitsavers.trailing-edge.com/pdf/dec/vax/microfiche/750/ECKAB-9.2__11-750_DPM___MICRO_DIAG__EP-ECKAB-DL-9.2__JUN_1987_bw.pdf)
- [DC617 SAC reference](https://pbx.sh/files/comet/EK-GA750-RM-001/EK-GA750-RM-001-SAC-DC617.pdf)
- [WBUS fixture evidence and schematic limits](rdm-wbus.md)

Passing this sequence establishes native monitor execution of test 003 on the
prepared synthesis RTL. It does not establish that the full `DI` suite passes,
that all RDM timer/trap functions exist, or that the new image has been tested
on a physical MiSTer.


## Native diagnostic control-file readback

The original monitor executed 002–006, then stopped during test 007
after rewriting the required STOP control-file byte. ECKAA's F803
DCS_CTRL_FILE equate (PDF p.40) and the SET_DCS_CF / CLEAR_DCS_CF routines
(PDF pp.86–89) specify a read-modify-write at the address selected by
F801, followed by a byte write to F800. Returning FF for F803 caused the
monitor to overwrite the other control-file bits. The integrated RDM
now reads the stored CF byte via F803, independently of the executing
microaddress. The host readback regression verifies a partial-byte update
preserves the 80-bit word and a different executing CF.

The original ECKAB test 007 listing (PDF pp.84–85) requires a stop at
1803 and WH=55555555; the DPM12 literal path is documented separately.
With the readback implemented, the original monitor runs diagnostics
002–00C consecutively. Test 001's PCS detection and test 00D's remaining
clock-stop issue after a long test span are tracked separately. Test 00D passes
when requested by itself (DI TE:D D), and CI checks that span independently. The early-suite CI regression
uses the actual captured original ECKAA image, PS/2 commands and DDR
cartridge path. Its independent pixel clock model is paused during the
diagnostic-only run; the normal monitor and display checks still exercise
the real display clock.
