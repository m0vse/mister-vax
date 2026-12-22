# ALK/ALP opcode decode: RBUS to WBUS

`python3 scripts/run_opcode_diagnostic.py` executes original ECKAB V09.01
**diagnostic 009** against `ka750_dpm`. It completes **54 monitor instructions,
24 actual DPM microinstructions and six successful tape comparisons**.

Each iteration executes the original four-word sequence at DCS addresses
1800–1803: NOP, load literal AAAAAAAA, read the literal using the selected
ALPCTL opcode, then stop. The six opcodes are:

| ALPCTL | DEC name | Selected WBUS source |
| --- | --- | --- |
| 047 | WX_R.Q_M | RBUS |
| 147 | WX_R.Q_XM | RBUS |
| 247 | WX_R.Q_D | RBUS |
| 057 | WX_D_R.Q_M | RBUS |
| 157 | WX_D_R.Q_XM | RBUS |
| 257 | WX_D_R.Q_D | RBUS |

The interpreter follows the tape's loop and indexed LOAD_FIELD operation,
inserting each 16-bit table entry into micro-word bits48–57, scrambling the
field and recalculating parity. It loads all four words through RDM MMIO;
received data comes from the actual DPM WBUS and the existing RDM WH adapter.
The tape's comparison data remains AAAAAAAA throughout.

## Source checks and implementation

No additional DPM RTL repair was needed. This uses the existing downstream
corrections, including the ALP BCD/bypass repair described in
[literal integrity](dpm-literal-integrity.md).

Sources checked:

- [ECKAB original diagnostic listing](https://bitsavers.trailing-edge.com/pdf/dec/vax/microfiche/750/ECKAB-9.2__11-750_DPM___MICRO_DIAG__EP-ECKAB-DL-9.2__JUN_1987_bw.pdf#page=88),
  PDF pp.88–89, source lines 1414–1518: test algorithm, four micro-words,
  six opcode values and expected data. This is V09.01 source within the
  V09.02 fiche collection.
- [KA750 original print set](https://pbx.sh/files/comet/MP01024_KA750_Field_Maintenance_Print_Set_Apr85a.pdf#page=28),
  PDF p.28, DPM10 E90: ALPCTL inputs to the DC615 ALK and ALK OP outputs
  6:4 and 1:0. PDF p.46, D-BD-L0002-0-27 ALPCTL FUNCTION CHART:
  rows 1/5, columns 1/5/9, DQ=3 select RBUS bypass for these six operations.
- [ALK/DC615 reference](https://pbx.sh/files/comet/EK-GA750-RM-001/EK-GA750-RM-001-ALK-DC615.pdf#page=9),
  printed p.48 (PDF p.9): the ALK normally passes ALPCTL bits6:4 and 1:0
  through to the ALPs; special functions can recode those signals.
- Pinned `comet-microcode/DEFIN.MIC`, ALPCTL section: bits57:48 and all six
  named encodings agree with the listing and chart.
- [ECKAA original monitor listing](https://bitsavers.trailing-edge.com/pdf/dec/vax/microfiche/750/ECKAA-8.7__VAX_11-750__UDIAG_MONITOR__EP-ECKAA-DL-8.7__JUL_1986_bw.pdf#page=202),
  PDF pp.202–204, LOAD_FIELD: source indexing, field bounds, inhibit-parity
  argument13 and inhibit-scramble argument14. PDF pp.233–238, INSERT_FIELD
  and CALC_PARITY: update the field and generate even group A/odd group B
  parity. The interpreter now supports the parity-enabled, scrambled form;
  test 006's parity-inhibited form remains supported. Test 008 shares the
  same parity calculation.

The testbench observes the actual DPM latched ALPCTL, ALK-to-ALP opcode,
active-low RBUS and DPM WBUS at the same M CLOCK edge used by the functional
RDM capture adapter. All six captures must show the selected opcode on both
control paths, RBUS=55555555 and WBUS=AAAAAAAA. The runner also requires
24 correctly addressed microinstructions with valid parity, six WH values
AAAAAAAA, and stop/trace at 1803. Observations containing X/Z are rejected.

## Regression and CI

The runner checks **40 injected faults**, each detected by the original
comparison with known received data:

- 32 WBUS capture-boundary stuck-bit faults, one opposite polarity per bit
  of the fixed AAAAAAAA pattern.
- Six opcode-input substitutions: replace one iteration's opcode with
  NOP ALPCTL 364, preserving parity and the other micro-word fields. The
  preceding iterations must pass; the selected iteration must execute the
  substituted opcode and report FFFFFFFF against AAAAAAAA. These are input
  sensitivity checks, not faults injected inside the ALK/ALP decoder.
- Disabled WBUS capture and disabled literal read.

Unit/module regressions verify that field insertion changes only bits48–57
and parity bits, preserves the other three micro-words and every control-file
byte, executes all six actual decode paths, rejects an uncaptured/unknown
observation, and detects a bad sixth opcode after five passing iterations.

The `dpm-diagnostics` CI job runs diagnostics 003–00B and uploads
`reports/diagnostics/opcode-decode/` with loaded DCS words, monitor trace,
actual microinstruction trace, capture-edge decode/data observations, original
comparisons and fault detections.

This establishes the six selected RBUS-to-WBUS decode operations for the
original fixed pattern. It does not establish all ALK/ALP functions, Q/D
register side effects, complete CPU initialization, original RDM electrical
timing, whole-CPU operation, synthesis or MiSTer fit. RDM/CCS boundary models
retain the scope documented for test 007.
