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
With this readback implemented, the original monitor first progressed
through diagnostics 002–00C consecutively. The subsequent clock-mode
and microtrap corrections extend the native span to 001–013. The early-suite CI regression
uses the actual captured original ECKAA image, PS/2 commands and DDR
cartridge path. Its independent pixel clock model is paused during the
diagnostic-only run; the normal monitor and display checks still exercise
the real display clock.


## Effective clock-mode readback

The original ECKAA BURST_CLOCK routine (PDF p.196, lines 7597–7635) starts
the clock by asserting the active-low DCS control bits and then polls both
F827 high bits. A nonzero field means stop to this routine. A longer test
span made this defect reproducible: during test 00D, the monitor observed
F827=C4 while microinstruction 1804 was still executing, wrote HALT and
reported the wrong stopped address. A cold 00D happened to finish before
the first poll.

F827 now returns the inverted effective positive SAC clock-control inputs,
including the CF STOP override, with the execution pointer in bits 5:0.
DPM17 and the DC617 SAC function table establish the positive HALT/RUN pin
polarity; ECKAA pp.40 and 42 establish the readback bit positions and
p.196 establishes their use. The RDM circuit drawing itself is unavailable.
The native board regression exercises all four control modes, and the
original monitor range regression exercises the failure boundary.


## PCS probe with L0008 installed

ECKAB1 lines 121–157 and 258–292 write 000AAAAA to F08000 and read
back the low 20 bits. A write-only model took the machine check on
the later read, giving BER 08000000 instead of the absent-board write
fault 0A000000. The programming port now reads the four physical
slices independently of the sequencer fetch port. For a present PCS,
lines 192–253 initialize all 8192 patch bits to one. The bench checks
that each transfer is a longword in increasing address order through
F07FFC. The successful clock stop branches to 100$ and reads the
final VA back through WHREG. The test checks the observed four bytes.

## PCS probe with no L0008 installed

Use `python3 scripts/run_native_dpm.py 1 1 --no-pcs` to leave the
programming interface disconnected for the absent-board regression.

ECKAB test 001 (PDF pp.59–64) expects an absent optional PCS to generate
a machine check and the masked Bus Error Register value 0A000000. The
original ROM already generated the NXM microvector, which was observed
on the actual CS bus at 0028 with MIC UTRAP L asserted. However the
clock continued into the ROM exception handler. The RDM now latches
the actual CS address at the M-clock edge of an enabled microtrap
(RDCTRL master halt and trap halt enables, bits 3 and 5; ECKAA PDF
p.41 and CPU_INIT p.161). It requests HALT and preserves CSTRP until
the monitor disables the halt. The original ECKAA handler then reads
the real BER via diagnostic microcode. CI requires the 0028 vector,
the NXM bit comparison and the quiet monitor completion.

The KA750 CPU Technical Description, section 2.2.6 microsequencing,
describes microtraps at the end of a microcycle and MIC vector selection.
The exact L0006 circuit remains unrecovered; this implementation uses
the documented clock/address/trap boundary.

ECKAC 059–05E compares actual processor visibility after the trap burst.
The original monitor reads the serial visibility register without issuing
a separate BUS_LOAD. Capturing the visibility pins at the same M-clock
edge as CSTRP preserves the trap vector and clock-inhibit signals before
the next address settles. The `059–05E` and `05F–060` spans complete
after original CPU ROM initialization. A cold RDM session can still fail
the translation-buffer comparison in `05A`.

DPM21 (print set PDF p.39, E58/E50 DH through DA) also now supplies
all sixteen DPM visibility scan signals from actual DPM/timer wiring.
The remaining 24 scan positions belong to other boards. Test 014 still failed after connecting those signals because the original
microcode used the control-file V_BUS_STROBE (bit 0), not the host
RDCTRL BUS_LOAD (bit 4). ECKAA p.40 defines the active-low control-file
order, and DPM21 wires the RDM V LOAD H signal to the two 74LS165
shift/load pins. The clock register model now samples the actual
visibility pins throughout the asserted latched CF load interval and
retains them on release. Both the latch and retained readback are
tested independently. An uninterrupted original monitor run
then completed tests 001–01E (30 diagnostics).
Test 01F exposed the backup-stack pointer, address and status logic gaps.
Its subtest 7 additionally branches the CPU to 1802 or 1800 while the
monitor expects DCS to stop at word 08, as shown in the ECKAB listing
PDF pp.160 and 163. The KA750 CPU Technical Description, section 2.3,
describes the RDM's independent microsequencer. The integrated DCS now
advances its own address during M CLOCK, uses F801 to preset that address,
and uses the CPU's upper address bits to select the DCS region. The CF
DCS_ADDR_CLEAR order resets its counter. F827 reads that same counter.
Legacy isolated fixtures can still select words directly with their CPU
address to exercise their original comparison procedures.

The original monitor now completes 01F, and independent native runs have
completed 021–029. CI requires the bounded spans 001–01F and 021–029.
Test 020 currently hangs on a MIC MDR-load stall, and test 02A exposes a
PHB trace-pending flag comparison failure.

The next PHB revision follows DC629 pp.259–260. Trace pending can be
loaded from the T flag during instruction service, from WBUS during a
PSL write, and cleared by MISC 12. The FPD flag also responds to MISC
1C and 1D. UBI14 E132 (D-CS-L0004-0-14) clears both MSEQ INIT storage
stages during DCLO and releases initialization after two M clock rising
edges. The previous immediate release allowed an extra ROM microinstruction
to overwrite the scratchpad register values prepared by the monitor.
With both corrections the original monitor completes tests 02A and 02B.

DC615 p.46 defines the shift-out pin for an ALU right shift as ASIO 00 L
and for a left shift as ASIO 31 L. Correcting the reversed ALK input
connections is independently checked against both driven and received
serial pin values. Test 02C completes with the corrected connections.
DC624 p.277 also specifies invalidating MDR LDD on a
read bus order; the PRK flip-flop K input now uses that polarity.

Local bounded original-monitor runs on this revision have passed 001–01F,
021–029, 02A–02C and 036–03E (52 tests). CI exercises the three adjacent
spans 001–01F, 021–02C and 036–03E. Test 020 still stalls on MDR LDD;
02D and 02E expose further ALK flag comparisons. The later diagnostics
remain under investigation.

The following ALK and rotator revisions extend the local original-monitor
coverage to 02D–030 and 051–059. DC615 pp.42–43 defines the disjoint ADD
and SUB orders and their opposite carry input polarities. Chart 4 p.54
specifies that an ALU right shift feeds ASIO 00 into the Q right-shift
input while an ALU left shift supplies zero in shift mode. The ALK Q mux
had the left-shift decode wired to its right-shift input. DC614 p.317
requires the SRK to release SBUS outside PL/SL readback; the cold-start
rotator trace showed the low byte remained at zero before latch selection.
The SRK now drives its bus contribution continuously from the decode.
The local bounded runs complete 65 DPM tests across the verified spans.
The next failure locations include 020, 031 and 05A.

The MiSTer physical test of d7a80f1 completed 021–029 and reported an
intermittent test 001 PCS probe failure. The earlier CI cold-start probe
passed. The native monitor bench can vary the command entry timing by
host clock cycles to exercise different RDM/CPU phases. Test 001 still
requires the actual 0028 machine-check vector and masked BER value.
Local cold-boot runs at command offsets 3, 7 and 12 all pass on the
reset-corrected RTL. The physical intermittency has not yet been reproduced.

The same native monitor runner can use `--mic-board` to load the original
BE-S030M-DE cartridge through the HPS download and RDM/8085/TU58 paths.
The ECKAA bytes on the two diagnostic tapes are identical. A local run of
`DI TE:1 5` printed MIC(L0003)-V07.03 and completed 001–005 with a quiet
return to MIC>. CI also exercises that bounded ECKAC range.

The physical MIC cartridge showed ECKAC test 001 subtest 2 at 00AA,
test 002 subtest 1 at 004D, and test 005 subtest 1 at 005E. The original
ECKAC V08.00 listing pp.95–100 identifies saved mode and the CAK cache
error register. In test 005 (pp.108–109), iteration 9 is the UTR
last-reference-hit register. The reported 01000000 indicates that it
remained set after BUS/PRINIT. DC626 pp.31,33 and DC627 pp.81–82 specify
transparent B-clock-qualified S/C address and selected write registers;
DC628 pp.388,390 specifies the analogous UTR address and reference-cache
latches and an asynchronous processor-initialize clear of last hit.
The preparation repairs implement those latch and clear behaviors, with
independent reference tests that also fail with the original RTL.

DC615 p.44 specifies TOG capture during multiply/divide setup as well as
the loop. The corrected ALK completes the original DPM 031–035 range.
CPU Technical Description Table 2-55 defines ASL.R.P rotation as minus
PL, independent of SL. With this SRK correction the monitor advances
through 05A–05F to a new SRK comparison failure in 060. CI targets 76
DPM tests plus the five original MIC board tests.

The physical 02A comparison at 006D (8FDF00FF versus CFDF00FF) singles
out PSL TP. Three repetitions each of 001 and 02A with deterministic
variable DDR response timing pass in the sampled RTL simulation. The
intermittent FPGA observations remain open pending physical retest;
CI repeats both comparisons and checks ECKAC with varied DDR timing.

On the e8be472 fitted image, physical MiSTer tests 02D–030 and 051–059
completed successfully, and 001 passed on the reported run. The next CI
revision targets 107 DPM tests, dividing the native monitor ranges among
three concurrent jobs to accommodate the longer rotator iterations.
Bounded runs complete 03F–041 and 042–050. DC614 p.320 specifies the
PL<-MSS position as the byte-priority bits followed by three zero bits.
The corrected byte rotation completes 060. ECKAB test 061 confirms that
BCD swap preserves all data bits; the forced most-significant bit applies
to FP FRACT. The revised SRM passes 060–063.

The UBI now implements DC630 interrupt priority and REI checks (pp.150–161),
including the original interrupt vector and pending-level register, and
routing the real timer, serial, and MIC error inputs. Test 081 completes
through the original monitor. The two DC611 CON arrays use separate
register-address selections and the existing TU58 protocol controller is
shared between the CPU and RDM byte paths. The original monitor completes
06D–070 before the next clock stall at 071. The UNIBUS device request and
grant sequencer and the full CPU tape boot sequence still require further
integration and validation.

The UBI03 E17/E29/E18 logic and MIC04 E44/E84 plus UBI15 E16 shift
registers (MP01024 PDF pp.48,77,89) restore the remaining 24 visibility
inputs and the MISC FORCE.TB, FORCE.CACHE and return inhibit signals.
The TU58 interrupt enters INT as BR7 through UBI15 E100; terminal serial
interrupt remains level 14. Native ECKAC 01E–020, which had failed its
parity function comparison, now completes. ECKAC 008–00C and 02B also
return quietly to the monitor. ECKAB 06A advances past its visibility
comparison to a later clock stall. The independent 07D–081 REI range
completes with the restored interrupt and UBI wiring. The required CI
catalog now covers 111 DPM and 14 MIC diagnostics, including a dedicated
MIC runner and package provenance for both original cartridges.

Physical testing of 176fa77 confirmed DPM 001–01F, 021–03E and 051–05F
and MIC 001–005. DPM 020 and MIC 006 still failed on that image.
DC624 p.277 leaves the MDR LDD flip-flop without a specified power-on
clear. Modeling it as initially valid allows the maintenance monitor's
direct MDR write to proceed. This initial state is an FPGA modeling choice;
the first actual read still invalidates the register. The DC607 p.221
MDR-zero decoding was also corrected using the DC626 p.34 CLK MDR order.
The original ECKAC monitor now completes 006–00C locally; the required
catalog adds 006 and 007. The remaining DPM 020 stall occurred on SOURCE
TB DATA (MSRC 1F). DC624 p.277 specifies CYC IN PROG L for the MMUX S1
flip-flop, and the corrected polarity allows the original DPM test to
complete through MIC with a three-cycle command phase offset. The CI
catalog adds test 020 for a total of 112 DPM and 16 MIC tests.

The CMI responder now implements the UI750 MAP, three empty BDP CSRs and
the M9313 UET register block (EK-UI750-TD-001 Figs. 2-4, 2-5, 2-8, 2-9
and Appendix A). Original ROM console physical deposits and examines at
F30800 and F30FFC correctly traverse the separate CMI register responder.
The UET emits BR and NPR requests; DMA, grant sequencing and BDP buffering
still need implementation.

Physical validation of 462f5f5 confirmed ECKAC 001–00C. ECKAB 020
advanced to error 009A, subtest 02, loop count 0C: the captured value is
FFFFFFFF, which the original listing explicitly requires to be unequal
to FFFFFFFF. ECKAB listing pp.166–169 identifies that iteration as
MSRC/WBUS_RNUM, immediately following the READ RBS micro-order.
With eight independent stack locations the failure reproduces in a single native monitor session running
`DI TE:1F 20`. Test 01F ends with RBSP=7 and RBS entry 1 containing a
register number of F. Test 020 writes entries 7 and 0, then READ RBS
loads entry 1 into RNUM. DC616 p.306 specifies that the stack retains its
contents and that the three-bit pointer advances on PUSH and READ RBS.
DC616 p.304 section 2.3.13 limits SPA output to WBUS bits 3:0.
The DPM combines outputs by wired AND, so the SPA contribution to bits
31:4 is all ones even while driving RNUM. The uninterrupted trace shows
MSRC 1C driving FFFFFFF1 (size 1 from entry 4F) and the following MSRC 16
driving FFFFFFFF (register F). Any zero in bits 31:4 would have to come
from another bus driver.
The ECKAA initialization routine (listing p.161) forces DC LOW and fetches
CS location zero; it does not issue a stack-clear operation. The user
confirmed on MiSTer that test 020 passes on its own and fails after 01F.
The ECKAB listing on p.161 distinguishes the two final read loops.
Subtest 8 sets an eight-iteration loop at line 5133. Subtest 9 clears
RBSP at lines 5145–5147 and sets a seven-iteration loop at line 5148.
An eighth read at the end of subtest 9 would wrap the pointer to zero
and invalidate the handoff reproducer.

The original separate bounded runs for 01F and 020 each passed. They missed
the failure when passing from one test to the next.

Tracing an uninterrupted monitor session shows that READ RBS takes
the pointer from 1 to 2 on the failing run. A second `DI TE:20 20`
therefore writes entries 2 and 3 and reads entry 4. The saved register
number is 0 there, and the monitor reads FFFFFFF0 and completes.
Even separate commands for 1F and 20 reproduce 009A without a fetch.

ECKAB 072 (listing pp.550–552) exercises IRD1TEST. The trace records
INSTR FETCH H at CS 1803 with the pointer returning to zero while
entry 1 still holds 4F. The two pushes in 020 then write entries 0 and
1 before reading entry 2. DC616 pp.304–306 specifies this pointer clear.
The intervening register-mode test 01E does not provide the clear.
Reproduce the three separate original commands with a single firmware
boot using `python3 scripts/run_native_dpm.py 20 20 --before 1f --before 72`.
The runner checks every transcript separately, including any error
before the final command. This sequence remains a separate instruction-fetch regression.

#### DC616 storage selection and uninterrupted DI

DEC EK-GA750-RM-001 p.306 §2.4.2 specifies six seven-bit latch words
and a three-bit pointer. The pointer increments on enabled PUSH and READ
RBS and clears on IFETCH or nonliteral CLR RBSP. DEC does not give the
physical word selects for pointer codes 6 and 7. The RTL now models these
as the first pair of the six words, keeping all eight pointer values
visible. This wrap is an inference, subject to confirmation by probing
a physical DC616 with distinct data at each address.

The ECKAB listing pp.160–164, lines 5122–5139 and table 25$, uses
alternating register numbers 0 and F. This cannot distinguish six words
with pair reuse from eight independent words. A chip test writes distinct
register numbers and sizes and checks the complete seven-bit readback.
In 020, table 3$ (lines 5665–5677), PSHSUB at pointer 7 stores RSPA 0
in word 1 and PSHADD at pointer 0 stores RSPA 0 in word 0. READRBS then
loads word 1. WBUS_RNUM drives FFFFFFF0 through the ordinary four SPA pins.
The monitor tests M[TEMP0] against FFFFFFFF at lines 5644–5645.

The integration checks use both `DI TE:1F 20` and plain `DI`. To run the
latter after preparing the clocked design, use
`python3 scripts/run_native_dpm.py --full-pass --initialize-cpu --serial-console --cycle-limit 12000000000 --timeout 20100`.
The original CPU initializes once before RDM entry. The monitor must
report 01 through E8 in order, print END OF PASS with count 01 and return
to MIC without a retry. Optional FP750 skips are recorded separately.

ECKAC 00D exposes three independent instruction-fetch errors. DC621
pp.252–253 selects the IRD ROM only for IRD1 or terminal IRDX, while
IRD1TST loads OSR and follows NEXT. MIC04 E65 NANDs INSTR FETCH H with
M CLK ENABLE H to clock PC BACKUP. DC617 §2.2.26 qualifies INSTR FETCH H
when GEN DEST INH L is high. With these corrections, ECKAC 00D's first
comparison passes and the second reaches a prefetch stall. The original
monitor independently completes 00E–011 and 013–014, and the ROM console
still executes START and CONTINUE from RAM. Test 012 is a separate stall.

The ECKAA BURST CLOCK routine (listing p.196) compares two successive
running DCS address reads and declares M CLOCK HUNG if they are equal.
The accelerated RDM 8085 was polling the divided FPGA clock too quickly
during live MIC prefetch cycles. A running F827 read now receives real
memory-interface wait states before sampling the actual address and
clock control bits. Reads after clock stop retain the usual latency.
The original monitor completes ECKAC 00D–014 and ECKAB 06A, 071–072
with this change. CI requires these ranges and checks the delayed read
against changing live bus values.

The M9313 UET now drives NPR transfers through the UI750 direct data path
(EK-UI750-TD-001 §3.3.2, Appendix A). The MAP selects a physical page;
DATI, DATO and DATOB use the addressed CMI byte lanes, including byte
offset and longword/page boundary wraps. The DMA and CPU memory requests
retain ownership through completion of the shared DDR port. The original
console successfully initiates UET writes and reads and examines the
resulting RAM contents. Buffered data paths, DATIP locking, parity and
full interrupt-grant sequencing are still outstanding.

The MS750 controller now exposes CSR0–2 and both preserved four-ROM
bootstrap sets at F20400–F207FF (EK-MS750-TD-001 §2.3, §3.19,
Table 3-7). The ROM bytes are pinned to the SIMH repository commit
45ccc78448bc4195609c96311d74da34876caa9d; independent PROM dump verification
remains pending. Original console examines verify the CMI ROM mapping,
boot-set selection and configured-memory result.

DC617 pp.293–295 and MP01024 DPM14/DPM17 define the priority and
active-low control-store address outputs of the SAC service-vector
logic. Correcting that logic allows native ECKAB tests 073 and 074 to
complete. The module regression exercises all 64 combinations of the
six pending requests. ECKAB 082–08E also complete with the expanded
CMI implementation.

`python3 scripts/probe_native_boot.py` mounts the preserved console tape
and enters B through the original VAX console. The first boot attempt
reaches microverification and reports %O with PC EF (failure code F1,
first execution-buffer comparison). The trace identifies an incorrect
cache write address during the second pattern; no TU58 block has yet
been requested by the native VAX bootstrap.

DC620 pp.343 and 345 clock the interval counter on the rising INC CLK
and clear the transfer request bit on the following B clock. The
registered INC CLK model preserves the transfer state during counter
load. Native ECKAB 075–079 now complete; ECKAC 015–01A also complete.
DC610 pp.92–93 define the sticky arithmetic trap, the PSL IV/DV bits,
and the ATCR read/processor-initialize clear; these are now connected to
the original DPM service path.

The boot probe now completes the original execution-buffer comparisons
and both TB group parity and summary comparisons, reaching CS 1731.
The PRK address latch uses the existing experimental request-spacing
qualification when retiring a prefetch. DC628 p.383 defines independent
HIT latches with asymmetric parity-disable terms; p.386 qualifies both
direct parity paths with EXAM TB ERR. The upstream HIT input was only
one bit wide. The STAT latch has a transparent output while STATUS VAL
is active, avoiding a stale status error during a fresh completion.
The parity summary preset path is inferred from the original
UVERFY.MIC group parity checks and DC628's parity-register clear rule.
The CI boot checkpoint requires actual original-ROM control flow past both
groups.

The interval timer transfer is a parallel load, so it must not generate
a carry out of IICR even when the preceding count was FFFF. Test 07A
now completes, and 07B completes using the reconstructed CCC arithmetic
trap. UBI14/15 ACLO synchronization, its initialization gate and SPFI
pulse are connected to the RDM's ACLO control bit and INT's power-fail
latch. The independent gate regression verifies blocked initialization,
pulse duration and retriggering after ACLO is released.

A longer native B-command run progressed through the original cache
verification and memory initialization and entered the preserved MS750
bootstrap ROM (PC F207BC). It then returned to the console with
`00000001 06`, before any TU58 request. The checkpoint regression
requires the completed XB/TB parity sequence; instruction tracing of the
bootstrap continues separately.

The ACLO synchronizer now preserves the simultaneous UBI03 E17 / UBI14
E132 transition when RSBC enables the E30/E65 pulse path at the edge
retiring ACLO. ECKAB 07C independently passes; CI requires 075–07C.
The ROM console and bootstrap-checkpoint jobs share the pinned
Verilator executable, with an input/bench fingerprint. The normal
console regression completed locally in 32 seconds of simulation.
The original Icarus invocation remains available for four-state checks.

Qualifying PREFETCH DEL with the existing FPGA request-spacing signal
prevents a completed RAM write from being misclassified as a new XB fill.
The original bootstrap transfer now copies all 1024 preserved MS750 ROM
bytes into CMI-backed RAM at FA00–FDFF. CI checks every doubleword after
the first instruction fetch from this relocated bootstrap. MTPR's original
IRDX CNT1 entry is 0390 (CMT098 MPRCHM.MIC p.853/884); the six documented
MPRCHM opcode rows are now recovered alongside the INTLOG table. The
bootstrap executes MTPR. The sampled DPM13/14 stack write is retired at
the end of the same M pulse to capture the settled control-store address
(0390 instead of a transient 039A), producing the correct return 0393.
The sampled stack regression changes its input during the M pulse. The
bootstrap subsequently completed BBC iterations and actual console tape
status reads, then reached BLBS. CONTRL.MIC pp.458–477 and 478–483
identify the complete control instruction dispatch table now recovered in IRDX.
The bootstrap then reached CALLG. PCALL.MIC pp.486 and 502 define CALLG
and CALLS operand dispatch through OS.ADD (0120) and PC.CALLG/CALLS (03A5).

SRK Table 3/4, pp.324–326, specifies a full-width sum greater than 32
for field crossing, and repeats the BCD/ASCII sign decodes in both
rotator-code groups. Native tests 0A1–0A6 pass with these corrections;
all 4096 PL/SL combinations and all sign status input patterns are checked.
The DCS selects the 1800–1FFF region (ECKAB 065 jumps to 1AAA while the
RDM independently sequences its store). The expanded address-select unit
check also verifies that the PCS range at 2000 releases the DCS.

DC624 p.283 uses the opposite of the refill selector for the two XB IN USE
pins. The full input truth table checks both pins. ECKAB A7 subtest 2 now
asserts GEN DEST INH L on the expected translation-buffer miss. UBI15 E28
(74S374 D0/Q0) registers this signal on M CLK L as PREV DEST INH L, which
is now wired to DPM16's BUT 20 input.

The ROM-initialized 06B fixture has independently completed all 124 original
comparisons with the three additional ADD REG ENA STATUS VALID qualifiers
removed. The later PRK and PREFETCH DEL retirement qualifications are still
present, and the FPGA keeps the address-enable guards pending wider native
regressions.

ECKAB A7–A9 passes with the DC624 and UBI15 corrections. DC629 pp.257–258
defines IRD1/IRD1TEST clearing of the status flags and step counter on the
enabled D clock, and simultaneous source OR behavior. ECKAB C1 now passes
with the corresponding PHB correction.

The actual bootstrap executed CALLG and submitted a valid TU58 READ for
512 bytes at byte offset 3072. The transmit loop then sent two additional
bytes because DPM16 E57's inversion of IR0 H before E66 input D5 was
missing (BUT35, SIGND CMP .NOT.IR0). The circuit regression exhaustively
checks the resulting three branch bits.

ECKAB C2–CD provides all native IRD1/IRDX address and inhibit tables.
The checked-in diagnostic extraction agrees with the 1,160 independently
transcribed CMT098 entries. All 3,072 recovered entries are now checked
through the actual DPM18 PROM models.

ECKAA BURST_CLOCK p.197 explicitly expects a captured address outside DCS
space during an enabled trap. ECKAB C2 executes IRD1 and checks the native
control-store address with no MIC error condition. The RDM now detects a
clocked departure from the DCS region, using the same halt enables and
CSTRP retention path. C2 completes all 256 opcode iterations. C3–CD also
complete through the original monitor and are required in CI.

The corrected DPM16 branch selector now transmits exactly the 14-byte TU58
READ packet. The native boot fixture checks that the CPU consumes all 512
payload bytes from the initial block-six read, comparing the actual media
address, delivered byte and CPU receive acknowledgment against the preserved
cartridge. CI also checks the two directory sectors copied to F600 and F800,
byte for byte, at normal TU58 pacing. The later MS750 bootstrap looks for
`PCSLOD.EXE`, which CON05 lacks, prints `?`, then reads block zero.
The preserved block-zero loader uses its count and starting block to begin
reading the 23-block BOOT58.EXE from block eight. The longer probe uses
accelerated tape pacing and an expanded cycle budget. With CON05, the
probe observed 26 read requests, including all 23 loader sectors. The CI
checkpoint compares all 11,776 bytes in RAM at the first instruction fetch
from C000. The original `B/800` boot now reaches `BOOT58>` with the
CAK read-rotation correction. R5 bit 11 selects manual loader operation
through the preserved CON05 cartridge. The normal-speed checkpoint
still verifies both directory blocks.

ECKAC 03C's original listing (fiche 2, frames D8–F8) carries the first
test address in Q through two LONLIT orders before storing and reading
the PTE. The literal value appears on the ALPCTL pins during those orders.
DC615's LLIT L pin definition forces opcode bits 6, 5, 4, 1 and 0 to
`01100`, releases the shift and WBUS drivers, and drives CARRY OUT L low.
The pin regression checks all 1,024 literal bit patterns. The original
MIC monitor completes ECKAC 03C–03F with this correction.

The BOOT58 trace reached its first CALLS at C102 and took a reserved
operand exception while reading the procedure mask at C8DD. CMT098
PCALL.MIC pp.486–487 uses READ with word size for this mask. DC627's
LATCHED READ ROT is set by READ ROT DEC, D CLK ENABLE and B CLK H, and
is cleared by STATUS VAL. Keeping it set through the following
microorders allows DC607 to rotate the returned data using the original
low address bits. The native console regression checks a PC-relative
CALLS with a nonzero mask at an odd address, its argument and RET.

ECKAB 0DC now scans the physical CCS ROM dump at its original addresses.
The RDM clocks the CSAMR address from M CLK L during the PARCHK/DC LOW
sequence and stops from the actual DPM parity output. The error at 17FD
stops the clock at 17FF, as specified by the ECKAB listing (fiche 7,
frames B5–C5). The original monitor reads that address from CSBUF.
An independent RDM test injects parity earlier in a scan and checks
the two-address delay and the retained stop address.

The CPU-initialized MIC suite also runs ECKAC 051–053, covering prefetch
incrementing and PC backup. A cold RDM session can still fault on those
tests before the CPU ROM initializes the translation buffer.

ECKAC 074 and 075 exercise the RDM memory address, data and holding
registers over the resolved CMI bus. MAIN32 enables the appropriate
driver and captures the actual bus value. CMICTL starts an address
phase and optional write-data phase, captures the reply or timeout,
and supplies CMI COMPLETE and both status bits to the monitor.
The unchanged 075 comparisons cover writes to fitted RAM and a
nonexistent address, including write-data readback on the shared bus.
The latched STROBE CHI control-file bit also supplies the MH capture
for test 076, which verifies CPU-driven write data on the same bus.
The master holds its address through a full B-clock phase so the CPU's
CMK can acknowledge the write-vector cycle in test 077.

The MS750 memory controller uses the check matrix in EK-MS750-TD-001
Figure 3-18. Each guest longword and its seven check bits share a DDR
word. The controller reports corrected and uncorrectable data on CMI,
and models the diagnostic check substitution and ECC disable modes from
Tables 3-3 and 3-4. The original ECKAC register test 07B completes. The
ECC unit regression exercises each single-bit and two-bit error position.
ECKAC 07F and 080 verify the CPU's handling of CMI error status. MIC18
E1 is a 74S27 NOR, and UBI03 E17 retains its inhibit signal from an I/O
operand address until the next instruction fetch. In DC628, the FPGA
holds the previous bus-error state through each SET pulse. A single
stretched STATUS VALID therefore records one error, and a later response
sets LOST ERROR.

ECKAC 07A verifies the write bus error interrupt. DC628 pp.387–388 use
WRITE BUS ERR L to reset the acknowledgement latch and require both
that acknowledgement and phase 1 to clear the interrupt. Its XB bus
error decode also tests each buffer's own status in the MSRC and BUT
paths, as specified on pp.394 and 396.

Run the loader-entry check with:

```sh
python3 scripts/probe_native_boot.py --checkpoint --fast-tape --budget 190000000 \
    --require-rom-copy --require-tape-data --require-directory-copy --require-boot58 --reuse
```

ECKAB 06B invalidates 128 translations during its own setup (ECKAB-9.2,
fiche 3 E9). MIC14 addresses the tag RAM with MAD31 and MAD15:09, and
MIC17 checks parity on both tags. In a cold RDM session the diagnostic
could hit an uninitialized tag with MAD31 set and fail with 00B3.
Running the original CPU `IN.INIT` initializes the other half before
entering the RDM. ECKAB 06B and 06C both complete after that sequence.
CI runs the original initialization before invoking each diagnostic.
On MiSTer, choose **Start VAX ROM console**, wait for `>>>`, then choose
**Start RDM console** and enter the monitor normally. Run `DI TE:6B 6B`
or `DI TE:6C 6C` at `MIC>`.

ECKAB D6–DB constrain 689 compatibility-mode decode PROM entries. DPM18
combines the PROM address with DC622's operand offset, so the recovery
preserves any PROM bit that the diagnostic comparison cannot distinguish.
The original monitor passes all six tests. D8 starts a burst after fetching
a micro-order with STOP in its control byte. ECKAA START_EXECUTION (listing
p.81) identifies the forced address and single tick used to load that word.
The RDM model suppresses the persistent STOP during that forced fetch and
still applies STOP when the same control byte is fetched during execution.
The functional model follows the monitor sequence. The L0006 circuit that
qualifies this signal remains unverified.

DA and DB run several micro-orders with the RDM supplying the address.
The original 8085 code relies on the VAX finishing that short run before
the next FETCH changes the DCS address pointer. On MiSTer the divided VAX
clock invalidates that assumption. The FPGA bus adapter defers the next
8085 read until it observes the VAX clock stop or reaches a bounded timeout.
The control-file STOP remains active during forced-address RUN. The unit
test checks both early completion and the timeout.

ECKAA §5.1.8 places ENTRACE on the next rising M clock. The RDM now uses
the latched control-file byte when sampling the address, allowing a branch
to be captured on the cycle that loads the following STOP control byte.
ECKAB 099 and 09A supply observable CCC branch values for combinations
that DC610 p.94 leaves undefined. The implementation leaves the other
undocumented combinations unspecified. Both tests now complete.

B4 and B5 report the microcode and hardware revision levels. CI accepts
their specific informational lines and still requires every requested test
marker and a clean return to the monitor prompt.
AD–AF likewise report the bench panel configuration. The long rotator
tests 03F–041 run as separate monitor commands in CI.

The MIC-board cartridge also completes every test from 021 to 039 in the
native bench. CI requires those spans in addition to 001–01A and 01E–020.

The native MIC suite also runs the cache data, tag and valid-bit march tests
01B–01D on separate runners and runs 040–045 as individual commands. The
CPU-initialized suite checks 063–066, including the unaligned read and
write data paths. Test 078 checks an RDM write and readback through the
main memory interface.

DC625 §3.3 returns the protection check in MICRO VECTOR 0 when the
bus function checks a supplied PTE. The result can indicate allowed
access even when the TB valid bit is clear. This correction advances
the original CPU-initialized ECKAC 067–06A run.

ECKAC 06B supplies the observable boundary case where DC625 p.10
lists access probes under both write-trap decodes. A translated
cross-page probe branches on vector 7. A probe with translation off
branches on vector F at the same address. The CPU-initialized
monitor completes ECKAC 06B–06C with those probe results.

DC628 p.382 qualifies any nonzero encoded microtrap with BUS UTRAP ENA.
The synthesis model qualifies the actual DC625 fault requests directly.
ENC0 also carries a non-trapping probe result. Keeping that result on
the vector output removes the feedback path through the trap decoder.
The original BOOT58 loader uses an indexed deferred CALLG whose pointer
at EB9E crosses a longword boundary. The console regression deposits
the same operand form, starts it through the original ROM, and checks
both the call result and the restored index register.

The native boot probe enters `BOOT58>` with the original console's
`B/800` command, types `LOAD VMB.EXE/START:200`, and checks that all
20,480 bytes from CON05 LBNs 34–73 reach RAM beginning at address
`0200`. The probe stops after BOOT58 returns to its prompt.

ECKAA §5.1.6 and the DCSCR definition identify the stop-on-micromatch
control. The RDM now compares the live control-store address on the M
clock edge and captures CSTRP when it stops the clocks. Its read response
is paced while the slower FPGA VAX clock runs to a match. ECKAC 081
completed two stops at 1801 during the original array-0 test, then
returned to the monitor prompt. All eight array diagnostics, 081–088,
completed as separate commands. CI checks the exact array announcements
and still rejects diagnostic errors within the reported range.

ECKAC V07.03 test 08C sets a read lock through the RDM, then issues
another read lock from the CPU. CMK keeps that pending CMI function
while the microcode increments a scratch register. The counter follows
the binary and set-only modes in DC623 p.124. The original monitor
accepted the timeout count and the preceding machine-check results.
The subsequent 08D–091 tests complete with the same RTL. Test 092
reports the optional writable control store is absent. The DEC V08
listing calls this test 093 (ECKAC pp.746–747, lines 7601–7726).
It tests the presence branch and requires checking the message against
the installed hardware. On the V07.03 cartridge the 092 trace shows a
CMI physical write of 00100000 to 00F00000 followed by BUT/WCSENA
with PRESENT L high and CS 1801. DPM E46 selects that input for BUT 27.
The regression requires this sequence and the absence message. It does
not exercise writable storage.

To run one uninterrupted MIC pass with the original RDM and CPU initialization,
use `python3 scripts/run_native_dpm.py --mic-board --full-pass --initialize-cpu --serial-console --cycle-limit 12000000000 --timeout 60000`.
The V07.03 tape must print every marker from 01 to 92 before its pass message.

On 24 December 2026 the owner reported completing the second cartridge
on the physical MiSTer through `WCS NOT INSTALLED`. This confirms the
original monitor's hardware result for the cartridge with the optional
store absent. The installed-store case still needs a writable store.

ECKAC 07A strobes VBUS before the CPU acknowledges the write bus
error. The RDM retains that explicit control-file sample when
capturing the later trap address. A burst without an explicit
strobe still captures VBUS with its trap vector.

The original monitor selects ECKAF on the DPM cartridge with
`DI DM TE:1 6` (ECKAA §5.1.1). ECKAF 003 identifies CLK CTRL 0 and 1
at F827 bits 6 and 7. Test 005 confirms that CLEAR CONTROL FILE
clears the F803 latch and that selecting the RAM address reloads it.
CI also covers 007–013, 018–01E, and 023–024.
These cover DCS sequencing and address drivers, WD/WH, control-file
strobes, and RDM CMI data and status.

The active high-NEXT source supplies parity through the DPM20 Q4
input. When the RDM supplies the DCS word, the parity contribution
comes from its latched high-NEXT bits. ECKAB 064–065 and ECKAF 020
now complete after previously taking a control-store parity trap
on odd-parity high addresses.

ECKAF 00B checks that the DCS leaves the unpopulated PCS address
range undriven. The resulting open-collector bus value also leaves
the original ECKAB 001 absent-PCS probe working.

ECKAF 013 shifts both logic levels through the VBUS register before
checking a parallel parity indication. Its CSAMR patterns identify
bit 14 as the active-low serial input and bit 15 as the shift clock.
ECKAF 00C also verifies that an enabled trap halt recognizes a
non-DCS address forced directly from CSAMR.

ECKAF 016 verifies TRPOFF readback from MAIN32 through STATUS.
ECKAF 017 verifies that STBINH holds the control-file latch while
the maintenance address changes. Test 021 checks clock detection.

ECKAF 022 verifies that a trace clock writes the preceding CSTRP
address to the first two DCS bytes and advances the DCS address.
ECKAF 014–015 exercise the CSAMR counter and the address captured on a
parity error. ECKAF 01F verifies that PAR STP halts the clock and that
the same parity error leaves the clock running with PAR STP cleared.
The CI ranges cover all 36 ECKAF tests from 001 through 024.

ECKAF 00C subtest 4 (fiche 1 J4, instructions 1365–1376) forces the
control-store address to 1800 with microaddress inhibit asserted. A
pending MIC trap from earlier tests cannot drive its vector while this
address is forced. Treating the raw trap request as an address transition
used to stop the clock at 1800 in the combined 007–00C command. The full
`DI DM TE:1 24` command now completes in a single monitor session. CI
keeps the 36 tests together to exercise that retained state and save
15 additional firmware and cartridge startups.

ECKAB 0AB (fiche 5 M4–O4) rotates a digit into each ALP slice and checks
the BUT/BCDCHK branch. The DC612 C output (Table 2, pp.110–114) already
combined all the slice carries. It terminated inside the ALU wrapper, so
the branch input was undriven. Connecting it to BUT lets the original
monitor distinguish 0–9 from A–F in all eight digit positions.

The original ECKAB 09C listing (fiche 4 M15–B16) reads the arithmetic
trap code after a sequence of 13 opcodes with DV enabled and IV masked.
The native trace shows a decimal request for 20 and E8. A later masked
integer operation used to overwrite code 6 with 1. DC610 pp.92–93 specify
the enable bits and the D clock edges. Qualifying the code write by the
corresponding enable is inferred from the ECKAB readback, since the
printed ATCR equation omits those enables. The code survives ATCR read.

ECKAB DE–E8 probe the optional FP750, as described in ECKAB6 (see
listing p.1318, lines 6201–6228). The original monitor prints
`TEST SKIPPED; FPA NOT PRESENT` for each of the eleven probes on the
current base CPU. The runner preserves the skips separately from
executed checks. Full FP750 operation still requires the accelerator.

ECKAB 09D–09E check the DC610 ALU state through the next control-store
address. `ALUS_DSDZ` latches decimal sign and zero (CMT098 DEFIN, field
32:25). The DC610 p.94 sign list omits nibble 5 and leaves the low latch
unspecified for this operation. ECKAB fiche 4 D16 and F16 distinguish
zero from a nonzero byte and include the negative digit `25`. Compare
signs keeps the saved high state and routes current sign XOR overflow
to CCBR bit 0.

ECKAB 0CE checks a compatibility-mode odd-address branch with both MOVB
and MOV. MP01024 DPM19 E31 decodes the latched DSIZE bits, which both
go low for byte operands. The BUT selector now receives the active-low
byte indication from the instruction's saved size. ECKAB fiche 6 N14
expects only the word operation at an odd VA to branch.

### Physical MiSTer check, 24 December 2026

The operator reported the RDM tests passed. The BE-S029O-DE capture
at 08:33 shows ECKAA V08.05 returning to MIC after both `DI TE:9C 9E`
and `DI TE:AB CE`. The latter reports FPA absent, boot device A, HALT,
microcode revision 5F and hardware revision FF. The DC610 callout
above these commands belongs to an earlier run. The capture does not
identify the RBF revision or show the RDM test range.

The follow-up MiSTer run confirmed DPM 090–092. Test 020 still reported
009A in subtest 02. Test 08F reported 0078 in subtest 01 with expected
00000008, received 00000000 and iteration 00000004. The last failure
matches the native monitor trace at CCOP2, IR 41, word result zero.

### DC610 sign and compatibility diagnostics

ECKAB 08F (pp.761–764) uses DEC logic-simulator patterns. DC610 p.91
leaves opcode and micro-order pairs outside its tables undefined. For
these pairs the RTL infers only the sign path that the listing checks.
In particular, the floating CCOP2 operation at IR 41 uses the low-word
zero inputs with the active-low carry pin. A zero word with carry out
at iteration 15 and a zero word without carry out at iteration 04
distinguish the two inputs. At iteration 22 the low byte is C0 and
bit 15 is clear. The floating result takes its sign from bit 15.

The regression boots the original cartridge and runs `DI TE:8F 9A`
in a single monitor session. For an independent UART check, use
`python3 scripts/run_native_dpm.py 8f 9a --serial-console`. Compare the
decoded serial transcript with the paper display through the final
`MIC>`. Physical confirmation of 08F requires the image with this decode.

ECKAB 098, listing pp.802–804, exercises the compatibility carry flag.
The first three additions all yield a zero sized result with carry out
and overflow set. The expected carry flags are 1, 0, 1 for IR 22, A6
and A0 respectively. Iteration A distinguishes IR 20 from A0. The
CCOP1 input polarity for this group is inferred from these additional
patterns. DC610 Table 6 specifies the ordinary compare under CCOP2.

ECKAB 096 (pp.793–795) checks the compatibility V inputs on CCOP2.
Vectors 04 and 0F both use IR 84 in byte mode. The sign of the byte
is set in 04 and clear in 0F, while WBUS31 goes from zero to one.
The expected flags follow WBUS31. Vectors 08 and 11 at IR 24 instead
separate long overflow from the upper-word nonzero test. DC610 Table 6
p.106 specifies both inputs on shift operations. Their selection for the
diagnostic's additional IR forms is inferred from the original vectors.

ECKAB 095 (pp.788–790) probes native CCOP2 overflow from the sized zero
signal, full result residue and sized overflow. ECKAB 097 (pp.797–800)
probes native CCOP1 carry. These additional selects are inferred from the
listing where DC610 leaves the opcode and micro-order pair unspecified.
The normal MOV CCOP2 still retains the previous carry. Four-state tests
vary the ALU inputs independently and check the selected bits for X.

### ECKAB 098 on the physical MiSTer

The owner reported that the 51f4526 image completed 01–97 in one DI,
including 20 after 1F and 8F. Both DI and DI TE:91 FF stopped at 98
subtest 01, comparison 0078, iteration 09 with expected C=0 and actual
C=1. The original monitor trace at CS 180C selects compatibility CCOP1,
IR B3 (BITB), byte size, WBUS 00000100, PSW 0110 and old NZVC 0000.
A four-state simulation of this vector returned X on the uncorrected
carry path. The two-state monitor simulation had returned zero.

DC610 Table 6 p.105 specifies sized sign and zero, cleared overflow and
preserved carry for BIT, BIC, BIS, their byte forms and XOR. The chip
regression checks B3 and varies incoming C separately from ALUC L
across the logical instructions. This decoder retains incoming carry
even when it differs from the ALU output.

## ECKAB3 test 068 with PCS installed

On physical builds `07bce9c` and `0b9c8a0`, the original V09.01
monitor reported 014B, subtest 01. A traced run on the sampled RTL
(`python3 scripts/run_native_dpm.py 68 68 --trace --serial-console`)
showed the following sequence.

* The presence probe reads back 000AAAAA. All 4,096 writes of the first
  pattern reach F08000 through F0BFFC in address order.
* The write loop stops on match 1801 with VA advanced to F0C000.
  The next FETCH selects DCS slot 0C. Its CF byte 75 resets the pointer.
  The resulting read from the write-only enable address takes vector 0028.
* In the unmodified ECKAB.EXE overlay at file offset D180, LOAD_DCS
  at relative 02D6 requests 11 hex words and FETCH at 02DF selects 0C.
  The 187 F800 writes match the words at relative 03CA through 0484,
  with CF transferred first. The next 11 bytes, the loop restart order,
  are outside that load. ECKAB-9.2 listing PDF pages 510 and 512,
  lines 1140–1142 and 1210–1281, show an extra order labelled 0A
  between 0B and 0C. Suppressing CF address clear on forced fetch
  changed the failure to 015D and was reverted.

The original monitor test remains open. To check the store independently,
run `python3 scripts/pcs_console.py --sweep` and enter the printed
commands at a cold CPU console. This overwrites PCS, RAM at 2000–2043
and 2100–2117 and CPU registers. Never run with a live patch or OS.
For each of the six ECKAB3 patterns, the VAX writes all 4,096 locations
before reading them back. Expected HALT is 2041 with R3=6 and R1=0.
A mismatch halts at 2043 with R0 pointing four bytes beyond the failing
address. The program passed on physical build `e0477a0` at 2 MiB.
