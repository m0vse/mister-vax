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
each burst. The six unmodified patterns passed before the ALP correction below;
storage-bit faults exposed the missing decode qualification.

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

## Storage-bit probe and ALP correction

The bit2/low probe originally left a fully known literal register `55555551`,
but captured `aaaaaaax` in WH. A waveform trace located the first unknown in
the low ALP slice's WMUX, before RDM capture. Its select vector was `11000`:
BMUX bypass and BCD adjustment were simultaneously enabled. The strict
one-hot mux correctly returned unknown for that conflicting decode. This was
a DPM decoder error, not an unknown literal latch or an RDM sampling fix.

The [KA750 original print set](https://pbx.sh/files/comet/MP01024_KA750_Field_Maintenance_Print_Set_Apr85a.pdf#page=46),
PDF p.46, **D-BD-L0002-0-27 ALPCTL FUNCTION CHART**, specifies direct
`WX←R`, `WX←Q` or `WX←S` bypass for DQ=3 in ALU rows 1/5 and odd-numbered
mux columns. For example, row 1, column 5 specifies `Q←Q; WX←R`.
The [ALP/DC608 reference](https://pbx.sh/files/comet/EK-GA750-RM-001/EK-GA750-RM-001-ALP-DC608.pdf#page=5),
printed p.63 (PDF p.5), describes BMUX selection independently of the ALU
operation and status signals. These sources establish the required behavior;
the board prints do not expose the gate array's internal transistor netlist.

`prepare.py` now qualifies `wmux_bcda_en_h` with `~dmove_h` in its generated
copy of `alpaludec.v`. It retains the normal BCD paths and the mux's strict
unknown default. The pinned upstream submodule remains unchanged. The probe
now produces known WH `AAAAAAAE`, and the original tape comparison rejects
it against `AAAAAAAA`.

The individual ALP regression exercises all 16 bypass opcodes over every
RBUS/SBUS nibble and both carry inputs (**8,192 cases**), plus four ordinary
BCD adjustment selections. Removing the repair must reproduce a bypass
failure. An actual-DPM regression also checks bit2 low/high through the
literal latch, WBUS and tape comparison.

```sh
python3 scripts/probe_literal_register_fault.py --bit 2 --value 0
```

This command now succeeds only when the original diagnostic detects the
known, exact one-bit corruption. Unknowns, transport failures, unexpected
captures and an undetected fault still fail the probe. Reports and generated
source go to `reports/diagnostics/literal-register-probe/`.

## Fault coverage

The CI runner detects **130 faults through original tape comparisons**:

- 64 WBUS capture-boundary faults: every bit stuck low and high.
- 64 literal-storage faults: every real latch bit stuck low and high.
- A literal latch that stops updating after its first load.
- A disabled literal read path.

Storage faults mask the value at the real latch's write in a test-only copy of
the prepared DPM; its clock, stored state, read driver and downstream logic
remain under test. The baseline build has no such instrumentation. Every
storage case must reach the original comparison with a fully known WH value
that differs in exactly the injected bit, and the actual active-low literal
register must agree. Faults inactive on the first pattern are detected on the
second. The held-latch regression passes pattern zero, then detects stale
AAAAAAAA when 55555555 is expected. No fault substitutes host-computed data
for captured WBUS values.

## CI and scope

The `dpm-diagnostics` job runs tests 003–009 and the unit/module regressions.
The named storage-bit probe and the ALP module regression also run in CI.
Test 008 artifacts in `reports/diagnostics/literal-integrity/` contain loaded
DCS words, monitor and hardware traces, six register snapshots, comparisons
and 130 fault detections. RDM/CCS timing and high-NEXT drive remain functional
boundary models. Full CPU initialization, general microcode execution,
physical RDM timing and broader ALP data coverage remain unverified.
