# Long Literal Register Data Integrity

`python3 scripts/run_literal_integrity_diagnostic.py` runs original TU58 ECKAB
V09.01 **test 008** against the actual `ka750_dpm`. It completes **54 monitor
instructions, 24 DPM microinstructions and six WBUS comparisons**:

| Iteration | Logical pattern | Actual active-low literal register |
| --- | --- | --- |
| 0 | AAAAAAAA | 55555555 |
| 1 | 55555555 | AAAAAAAA |
| 2 | 33333333 | CCCCCCCC |
| 3 | 0F0F0F0F | F0F0F0F0 |
| 4 | 00FF00FF | FF00FF00 |
| 5 | 0000FFFF | FFFF0000 |

Each iteration reloads and executes the four-word DCS sequence introduced by
test 007. The actual M CLOCK trace must show addresses 1800–1803 six times.
The original test compares WH against the current pattern; additional checks
record the real literal-register contents and verify capture/stop state after
each burst. No new DPM logic correction is required for these six patterns.

## Monitor operation added

The runner now implements SA01PAT's long-literal form and alternate data
destination. It complements the selected pattern into logical micro-word bits
31–62, scrambles it using the recovered DCS pin map, and updates the even/odd
micro-word parity bits. Other micro-orders and the control-file byte remain
unchanged. The uncomplemented pattern goes into the tape's comparison-data
location. This generates input microcode; received data still comes only from
the actual DPM WBUS and RDM WH capture.

Unlike test 007, this tape test does not set EXPUTRAP. The interpreter permits
that documented form while retaining the bounded hardware burst and strict
handling of unknown values. Tests check field/control preservation, parity,
six successful register updates, and the complete 24-word hardware trace.

Sources checked: [ECKAB diagnostic listing](https://bitsavers.trailing-edge.com/pdf/dec/vax/microfiche/750/ECKAB-9.2__11-750_DPM___MICRO_DIAG__EP-ECKAB-DL-9.2__JUN_1987_bw.pdf),
PDF pp.86–87 (V09.01 test 008), and
[ECKAA monitor listing](https://bitsavers.trailing-edge.com/pdf/dec/vax/microfiche/750/ECKAA-8.7__VAX_11-750__UDIAG_MONITOR__EP-ECKAA-DL-8.7__JUL_1986_bw.pdf),
PDF pp.168–170, PATTERN_GEN lines 6377–6513. The latter explicitly complements
the pattern, inserts bits31–62 and enables parity generation. The existing
DPM12 literal-register wiring checks are described in [test 007](dpm-long-literal.md).

## Fault coverage and separate unresolved probe

The passing CI runner detects **66 faults through original tape comparisons**:
all 32 WBUS bits stuck low and high, a literal latch that stops updating after
its first load, and a disabled literal read path. The latter two faults inhibit
the real latch clock or literal read driver in the simulation testbench; they
do not replace WH data with a host-computed value. The held-latch regression
passes pattern zero, then detects stale AAAAAAAA when 55555555 is expected.

**A broader literal-storage fault sweep remains unresolved and is not included
in those 66 detections.** Perturbing storage bit2 low on the first pattern
produces the known literal value 55555551 but unknown downstream WH bits
(`aaaaaaax`). Moving injection from the output bus to a single instrumented
latch-write expression did not remove the unknowns. The cause has not been
isolated; this is not claimed as either confirmed hardware behavior or a
correctly diagnosed stuck-register fault. Unknown selected values remain hard
failures, never accepted as a passing comparison or successful fault detection.

A separate failing reproduction is preserved:

```sh
python3 scripts/probe_literal_register_fault.py --bit 2 --value 0
```

It compiles a test-only copy of the prepared DPM with a mask at the literal
latch write. The baseline and normal CI diagnostic use the unmodified prepared
DPM, with no such instrumentation. Probe reports and generated source go to
`reports/diagnostics/literal-register-probe/`; the probe intentionally exits
nonzero on the current unknown-value result and is not a green CI check.

## CI and scope

The `dpm-diagnostics` job runs tests 003–008 and the unit/module regressions.
Test 008 artifacts in `reports/diagnostics/literal-integrity/` contain loaded
DCS words, monitor and hardware traces, six register snapshots, comparisons
and 66 fault detections. RDM/CCS timing and high-NEXT drive remain functional
boundary models. Full CPU initialization, general microcode execution,
physical RDM timing and broader ALP data coverage remain unverified.
