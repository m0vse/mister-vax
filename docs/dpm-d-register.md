# D Register Data Test

`python3 scripts/run_d_diagnostic.py` executes original ECKAB V09.01
**diagnostic 00D** against `ka750_dpm`: **30 monitor instructions, 18 actual
DPM microinstructions and three successful original comparisons**.

The test uses AAAAAAAA, 55555555 and 33333333. Each iteration reloads and
executes the original six-word sequence:

| Address | Operation | ALPCTL |
| --- | --- | --- |
| 1800 | NOP | 364 |
| 1801 | Load the current pattern into LONLIT | Literal format |
| 1802 | D←LONLIT through RBUS and W-MUX | 257, WX_D_R.Q_D |
| 1803 | Q←D, while W-MUX selects RBUS | 247, WX_R.Q_D |
| 1804 | Read old Q to RDM WH | 2C7, WX_Q.Q_D |
| 1805 | NOP, STOP CLOCK | 364 |

The interpreter reuses the original pattern insertion, DCS/MMIO, FETCH, BURST
and tape comparison paths. Its test-specific burst target is five; the stored
STOP control-file byte and bounded hardware polling remain mandatory. Other
diagnostics retain their own four- or five-word sequence lengths.

## Original-source checks

No new RTL repair was required. Sources checked:

- [ECKAB diagnostic listing](https://bitsavers.trailing-edge.com/pdf/dec/vax/microfiche/750/ECKAB-9.2__11-750_DPM___MICRO_DIAG__EP-ECKAB-DL-9.2__JUN_1987_bw.pdf#page=97),
  PDF pp.97–98, source lines 1814–1924: three patterns, six micro-words,
  D load, D-to-Q transfer and original comparison. This is V09.01 source
  in the V09.02 fiche collection.
- [ALP/DC608 reference](https://pbx.sh/files/comet/EK-GA750-RM-001/EK-GA750-RM-001-ALP-DC608.pdf#page=5),
  printed p.63 (PDF p.5): the four-bit D register is loaded only from W-MUX;
  Q can load from A-MUX or W-MUX. Printed p.61 (PDF p.3) specifies loading
  enabled Q/D registers on the rising QD CLK L edge.
- [KA750 original print set](https://pbx.sh/files/comet/MP01024_KA750_Field_Maintenance_Print_Set_Apr85a.pdf#page=46),
  PDF p.46, D-BD-L0002-0-27 ALPCTL function chart: row5/column9/DQ3
  implements 257, row1/column9/DQ3 implements 247, and row1/columnB/DQ3
  implements 2C7. These specify the D load, D-to-Q transfer and Q read.
  DPM01, PDF p.19, shows RBUS, WBUS and QD CLK L connected to ALP E98;
  DPM17, PDF p.35, shows the SAC/QD clock-enable and E65 gating.
- Pinned `comet-microcode/DEFIN.MIC`, ALPCTL section: the same three named
  encodings agree with the listing and chart.

The board drawings expose the ALP connections; the chip reference and
function chart supply the internal functional behavior. No transistor-level
D-register equivalence is claimed.

## Actual storage and data-path observations

At the WH capture edge, the bench samples all eight actual ALP D-storage
nibbles (`dreg_l`) and Q nibbles. The D RTL stores an active-low vector, so
both that vector and its positive logical value are recorded. The runner
requires D, Q, WBUS and WH to equal the current pattern, the literal and D
stored vectors to hold their complements, the actual 257/247/2C7 micro-orders
to execute with valid parity, and stop/trace at 1805.

The original tape compares WH with its pattern data. The added observations
do not supply expected data to hardware or replace the actual register path.
Unknown selected D/Q/data observations remain errors.

## Fault regression and CI

The original comparison detects **134 injected faults**:

- 64 D-storage faults: each actual `dreg_l` bit forced stuck low and high.
  These polarities refer to the RTL's active-low stored vector. Every
  detection must show exactly one changed logical bit in D, Q, WBUS and WH,
  while LONLIT remains correct. Faults inactive for AAAAAAAA must pass its
  comparison and fail on 55555555.
- 64 WBUS capture-boundary faults: every bit, both polarities.
- Disabled D writes, disabled D-to-Q A-MUX input, disabled Q writes, disabled
  ALP WBUS output enables, disabled literal read and disabled WH capture.

The D-to-Q input fault forces the ALP A-MUX values low in this test sequence;
D still loads correctly through the independent RBUS/W-MUX bypass, but Q and
WH become zero. The D-write fault instead leaves D at its initial RTL value.
Separate unit regressions distinguish those observations, check both stored
bit polarities, preserve all five unchanged micro-words and every control-file
byte, and verify that only the literal field and its parity change.

Storage-bit forces target constant bit selections on the real D registers and
are inactive in the baseline. The remaining bits retain their real clocked
behavior. Only known received data rejected by an original tape comparison
counts as detection.

The `dpm-diagnostics` job runs diagnostics 003–00D and uploads
`reports/diagnostics/d-register/`: comparisons, loaded DCS words, monitor and
hardware traces, capture-edge D/Q/decode/data observations and 134 fault results.

This establishes the original three-pattern D test and its D-to-Q read path.
It does not establish all D/ALP operations, complete CPU initialization,
original RDM electrical timing, synthesis or MiSTer fit. The upstream
register power-on values remain simulation assumptions; the successful
baseline requires the real clocked load of each pattern.
