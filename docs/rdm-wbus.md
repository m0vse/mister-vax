# KC750 WBUS register interface and diagnostic execution

The original RDM system ROM is now available and hash-verified; see
[RDM firmware and TU58 boot](rdm-tu58-boot.md) for provenance and the remaining
hardware boot work. The fixture below does not execute that ROM.

`python3 scripts/run_wbus_diagnostic.py` executes the **original TU58 ECKAB
V09.01 test 003** against `models/ka750/rdm/wbus_registers.v` in Icarus. It
checks the source tape's pinned SHA-256 before extraction, interprets the tape's
instructions, follows its loop and SKIP, and reaches END_TEST after 66
instructions and six 32-bit comparisons. The expected values are produced by
the monitor's pattern generator; received bytes come only from the RTL WH
register over a subprocess byte-transaction interface.

The `dpm-diagnostics` CI job also reruns the original test with all 64 individual
stuck-low/stuck-high WBUS faults. A fault must fail at COMPARE_REG/IF_ERROR;
an unrelated interpreter failure is not accepted as fault detection. Unknown
RTL read values, unexpected simulator termination, response timeouts,
unsupported operations and instruction-budget exhaustion fail execution.

## What is and is not verified

This is a **functional RDM WBUS fixture**, not a complete RDM or an execution
of the 8085 monitor binary. Its host interpreter implements only the pseudo-op
forms reached by this test. INIT_THE_WORLD is explicitly adapted to reset the
WBUS fixture; CPU_INIT, FETCH_0, CMI initialization and front-panel handling are
not emulated. There is no CPU clock, CCS ROM or DPM instance in this fixture.
The original test assumes an operational RDM and other boards releasing WBUS;
a passing result verifies this register/bus path, not DPM computation or a
complete board's startup state.

**RDM circuit-level schematic verification remains incomplete.** The available
KA750 April 1985 print set contains the DPM bus boundary, but no L0006 RDM
circuit sheets. Searches of the resource collection, Bitsavers' VAX/750 index,
Manx's KC750 catalog and Internet Archive did not locate those drawings.
Manx catalogs EK-KC750-TM-002 but does not supply an online copy; the old
`oldcomputers.dyndns.org` copy now redirects to a login page. No unavailable
sheet is claimed as inspected. In particular, treating maintenance bit 3's
rising transition as the WH capture event is a functional interpretation of
the software's pulse sequence. Whether the physical WH uses that edge, the
opposite edge, or a transparent latch still needs the RDM drawings. This test
alone cannot distinguish those implementations.

## Evidence checked

| Interface behavior | Evidence and limit |
| --- | --- |
| F81D maintenance, F82C–F82F WD, F830–F833 WH | ECKAA listing PDF pp.39–41; LOAD_REGISTER pp.171–172 writes successive bytes. Tape test operands match these addresses. |
| Maintenance bit 4 enables WD on WBUS; bit 3 strobes WBUS into WH | ECKAA p.41 equates MAINT_WD_TO_WB=10 hex, MAINT_WB_TO_WH=08 hex; ECKAB pp.67–68 documents and implements the pulse. |
| Sequence 15, 1D, 15, 05 hex | Original ECKAB test 003 source, lines 528–543 (PDF p.68), and tape bytes at overlay offsets 74–76 hex. Enable, strobe, remove strobe, release driver; WH must retain its capture afterward. |
| Six patterns and inclusive loop | ECKAB pp.67–68; ECKAA PATTERN_GEN pp.168–170 and BEGIN_LOOP/END_LOOP pp.162–166. Tape loop starts at 0 and ends at 5. |
| Data relocation, byte access, compare and branch | ECKAA LOAD_REGISTER pp.171–172, COMPARE_REG pp.180–181, SKIP pp.173–174. Virtual data/branch addresses are relative to the first NEW_TEST instruction, not the overlay header. |
| Active-high WBUS connects inputs and output drivers | KA750 April 1985 print set p.19, D-CS-L0002-0-1 (DPM01): WBUS 00–03 H on connector C28/C24/C16/C12 connects scratchpad data inputs and ALP WB outputs. This verifies bus polarity and the shared-bus boundary, not RDM capture circuitry. |

The ECKAB V09.02 volume preserves the V09.01 test 003 source (visible in its
page header), matching the tape version for this test. The ECKAA listing is
V08.07 while the tape monitor is V08.05: this runner uses documented pseudo-op
semantics and does not claim byte-for-byte monitor equivalence.

Sources: [ECKAA monitor listing](https://bitsavers.trailing-edge.com/pdf/dec/vax/microfiche/750/ECKAA-8.7__VAX_11-750__UDIAG_MONITOR__EP-ECKAA-DL-8.7__JUL_1986_bw.pdf),
[ECKAB diagnostic listing](https://bitsavers.trailing-edge.com/pdf/dec/vax/microfiche/750/ECKAB-9.2__11-750_DPM___MICRO_DIAG__EP-ECKAB-DL-9.2__JUN_1987_bw.pdf),
[KA750 print set](https://pbx.sh/files/comet/MP01024_KA750_Field_Maintenance_Print_Set_Apr85a.pdf),
[Manx KC750 catalog](https://manx-docs.org/search.php?cp=1&q=KC750).

## Implementation and checks

The synthesizable register subset has explicit WBUS input, drive data and
drive-enable ports. The simulation bridge resolves a real four-state tristate
bus with pull-ups and an optional independent driver. The register captures
WBUS input, never WD directly. Only maintenance and WD writes, and WH reads,
are accepted. Maintenance bits other than the two WBUS controls are retained
and exposed but have no modeled CPU/DCS side effects in this isolated fixture.
Reset deterministically clears this fixture; it is not a physical RDM
power-on register-value specification. The host write clock abstracts an
8085 byte transaction rather than recreating its bus timing.

Independent RTL checks cover external bus capture, little-endian WH reads,
individual WD byte writes, WH retention after strobe removal and after WD
changes, bus release, reset, electrical contention producing X, and rejected
unknown/read-only accesses. The instruction runner checks complete six-pattern
execution separately and faults every bus wire in both polarities.

Reports are in `reports/diagnostics/wbus/`: `execution.json` includes the
instruction trace, transactions, comparisons, fault results and scope limits;
`rtl.log` contains baseline bus responses; `compile.log` records compilation.
`fault-latest.log` is scratch output for the final injected fault, while all
64 fault results are retained in JSON. A stale success report is replaced
with `incomplete` before compilation, so failed reruns cannot leave a previous
pass in place.
