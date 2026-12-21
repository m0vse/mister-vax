# Control Store Bus Integrity

`python3 scripts/run_control_store_diagnostic.py` runs original TU58 ECKAB
V09.01 **test 006** against the actual `ka750_dpm` RTL. All five subtests
complete: **168 instructions, 15 parity comparisons and 15 DCS loads**. Healthy
hardware skips the four single-bit isolation loops and executes all eleven
patterns in the final subtest. Injected faults exercise the isolation loops.

The runner detects 166 injected faults: each of 80 control-store lines stuck
low and high, three pairs of lines tied low, and three pairs simultaneously
stuck low. Pairs cover the odd field, even field and a cross-field case. These
are representative two-line checks, not exhaustive coverage of all pairs.
Only failures identified by a tape parity comparison count as fault detection;
timeouts, unknown values and unsupported interpreter operations fail the run.

## DPM correction checked against the drawing

The [KA750 April 1985 print set](https://pbx.sh/files/comet/MP01024_KA750_Field_Maintenance_Print_Set_Apr85a.pdf)
was visually inspected at DPM20 (PDF p.38). **Q4, a 2N2369 transistor, inverts
CS HNEXT PAR H from connector A10 before E12 input D3.** The upstream Verilog
omits that inversion. Preparation now restores it in the group B parity
expression; the pinned upstream submodule remains unchanged.

`tests/ka750/dpm_parity_tb.v` independently checks the DPM parity path without
RDM or the monitor interpreter: a valid baseline, all 80 single-bit flips and
128 mixed words. Its expected result comes from the two complete logical
40-bit parity groups rather than reproducing the nested chip equations. The
regression recompiles with the Q4 correction removed and requires a parity
mismatch, demonstrating that it catches the original defect.

## DCS and external board boundaries

The functional RDM DCS model stores 64 words of 80 data bits plus an 8-bit
control file. F801 selects a word; consecutive F800 writes supply the control
byte first and then ten data bytes, as ECKAA WRITE_DCS specifies. Tests check
byte order, control-file preservation, word increment and unknown unwritten
SRAM. The control-file byte is stored. [Test 007](dpm-long-literal.md) adds the
STOP, TRACE and WBUS-capture execution subset; complete RDM sequencing remains
outside the fixture. This diagnostic uses word zero with the CS address externally
held at 1800 hex, so it does not need automatic DCS sequencing.

The 80-bit DCS wiring permutation is recovered from the hash-verified tape
monitor, ECKAA V08.05 offset 0C84 hex, and checked as a complete permutation.
The RTL pin map is separately checked against all 80 entries. The original
ECKAA listing's DCS_BIT_MAP (PDF pp.65–66) and INSERT_FIELD (pp.233–236) describe
this scrambling. LOAD_FIELD preserves the tape's explicit inhibit-parity flag;
the interpreter does not manufacture parity results or repair test patterns.

UBI03 (print-set PDF p.104) E2/E4 latches BUS/FPA and returns the 74S280 EVEN
output. The fixture models that small external parity path and the latched
high-NEXT parity contribution normally supplied by the control-store hardware.
The actual DPM combines those inputs with its own latched micro-orders and
produces `cs_par_err_h`. A functional front-panel latch exposes that signal at
F820 bit5; DC LOW clears it. Full UBI, CCS/PCS, physical RDM timing and CPU ROM
execution remain outside this fixture. Idle clock tests now use a valid odd
parity bit and the modeled external parity inputs rather than the previous
all-zero fixture inputs.

## Interpreter and source checks

[Original ECKAB listing](https://bitsavers.trailing-edge.com/pdf/dec/vax/microfiche/750/ECKAB-9.2__11-750_DPM___MICRO_DIAG__EP-ECKAB-DL-9.2__JUN_1987_bw.pdf),
PDF pp.74–83, preserves V09.01 test 006. The
[ECKAA listing](https://bitsavers.trailing-edge.com/pdf/dec/vax/microfiche/750/ECKAA-8.7__VAX_11-750__UDIAG_MONITOR__EP-ECKAA-DL-8.7__JUL_1986_bw.pdf)
supplies WRITE_DCS (pp.80–81), LOAD_FIELD (pp.202–204), conditional SKIP
(pp.173–174), and comparison/error semantics. The assembled dispatch addresses
03CE–0406 establish a contiguous table: LOAD_FIELD is opcode 38 and LOAD_INDEX
is 40. Earlier decoder comments/tests incorrectly inferred holes after 36;
those have been corrected using the assembled addresses and actual tape.

The new interpreter subset supports SUB_TEST, field insertion, DCS loading,
conditional error branches and reusable isolation loops. It enters with an
explicit stopped fixture setup because this overlay has no INITIALIZE opcode.
It does not execute the 8085 monitor binary. Original diagnostics 003–005 remain
CI regressions. Artifacts under `reports/diagnostics/control-store/` contain the
instruction trace, physical DCS records, comparisons, fault identifications
and simulator logs; stale success is cleared before execution.
