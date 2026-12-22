# Q Register Data Integrity and Data Path Test

`python3 scripts/run_q_diagnostic.py` executes original ECKAB V09.01
**diagnostic 00C** against `ka750_dpm`: **168 monitor instructions, 90 actual
DPM microinstructions and 18 successful original comparisons**.

The outer loop uses the six original patterns AAAAAAAA, 55555555, 33333333,
0F0F0F0F, 00FF00FF and 0000FFFF. For each pattern, an inner loop executes
three Q-to-WBUS read opcodes:

| ALPCTL | DEC name | Read result |
| --- | --- | --- |
| 2C7 | WX_Q.Q_D | WBUS receives old Q |
| 2D7 | WX_D_Q.Q_D | WBUS and D receive old Q |
| 0D7 | WX_D_Q.Q_M | WBUS and D receive old Q |

Every iteration reloads and executes the original five-word sequence:

| Address | Operation |
| --- | --- |
| 1800 | NOP |
| 1801 | Load the current pattern into LONLIT |
| 1802 | Transfer LONLIT to Q using ALPCTL 3C7 |
| 1803 | Read Q to RDM WH using the selected opcode |
| 1804 | NOP, STOP CLOCK |

The interpreter uses the existing complemented long-literal insertion,
indexed LOAD_FIELD with parity generation, RDM MMIO and original comparison
paths. It permits this test's five-word burst while retaining the stored
control-file STOP check and bounded polling. The hardware trace capacity is
now 256 entries, with a hard limit, so all 90 executed microinstructions are
retained. Earlier diagnostics retain their four-word target and checks.

## Source checks and observations

No new RTL repair was needed. Sources checked:

- [ECKAB diagnostic listing](https://bitsavers.trailing-edge.com/pdf/dec/vax/microfiche/750/ECKAB-9.2__11-750_DPM___MICRO_DIAG__EP-ECKAB-DL-9.2__JUN_1987_bw.pdf#page=94),
  PDF pp.94–96, source lines 1685–1812: six patterns, nested loops, five
  original micro-words, opcode table and original comparisons. The third
  opcode is **0D7**, not 0C7. This is V09.01 source in the V09.02 collection.
- [ALP/DC608 reference](https://pbx.sh/files/comet/EK-GA750-RM-001/EK-GA750-RM-001-ALP-DC608.pdf#page=5),
  printed p.63 (PDF p.5): each ALP contains a four-bit Q register, sourced
  from A-MUX or W-MUX. The clock description on printed p.61 (PDF p.3)
  specifies loading enabled Q/D registers on the rising QD CLK L edge.
- [KA750 original print set](https://pbx.sh/files/comet/MP01024_KA750_Field_Maintenance_Print_Set_Apr85a.pdf#page=46),
  PDF p.46, D-BD-L0002-0-27 ALPCTL function chart: row1/columnF/DQ3 loads
  Q from RBUS for 3C7; row1/columnB/DQ3, row5/columnB/DQ3 and
  row5/column3/DQ3 select Q for the three read opcodes.
  DPM01, PDF p.19, shows QD CLK L entering low-nibble ALP E98;
  DPM17, PDF p.35, shows the SAC/QD clock-enable and E65 clock gating.
- Pinned `comet-microcode/DEFIN.MIC`, ALPCTL section: names and encodings
  WX_S.Q_R=3C7, WX_Q.Q_D=2C7, WX_D_Q.Q_D=2D7 and WX_D_Q.Q_M=0D7 agree
  with the listing and chart.

At the actual WH capture edge, the bench samples all eight physical ALP Q
nibbles, the DPM's latched ALPCTL, ALK-to-ALP opcode and WBUS. The runner
requires Q and WBUS to equal the current pattern for all 18 captures, the
literal register to hold its active-low complement, the correct opcode to
have executed, valid micro-word parity, and stop/trace at 1804. The original
tape then compares WH with its pattern data.

These opcodes can reload Q from D or M as they read its old value. Therefore
the observation records Q at capture, rather than treating the final Q value
after STOP as the value that supplied WBUS. No expected data is substituted
for the sampled Q, WBUS or WH values. Unknown selected observations remain
hard failures.

## Fault regression and CI

The original comparison detects **132 injected faults**:

- 64 Q-storage faults: each actual Q-register bit forced stuck low and high.
  The other Q bits retain their real clocked behavior. Each detection must
  show exactly that bit changed in captured Q, WBUS and WH, with the literal
  register still correct. Inactive first-pattern faults must pass the first
  three reads, then fail on the next pattern's first read.
- 64 WBUS capture-boundary stuck-bit faults: every bit, both polarities.
- Disabled Q write enables, disabled ALP WBUS output enables, disabled literal
  read and disabled WH capture.

Faults are testbench-only and inactive in the baseline run. Q bit forces use
constant bit selections on the real register storage; they do not replace Q
with a host-computed expected pattern. Only a known received value rejected
by the original comparison counts as fault detection.

Unit/module regressions check all 18 pattern/opcode combinations and the
complete 90-word trace; preserve the three unchanged words, all control-file
bytes and all non-field/non-parity bits; verify a Q bit fault after three
passing comparisons; and distinguish disabled Q writes from disabled Q
output with real Q observations.

The `dpm-diagnostics` CI job runs diagnostics 003–00C and uploads
`reports/diagnostics/q-register/`: original comparisons, DCS words, monitor
and hardware traces, capture-edge Q/decode/data observations and all 132
fault detections.

This establishes the original Q data-integrity/read-path matrix. It does not
establish all Q shift functions, all D-register side effects, all ALP/ALK
operations, complete CPU initialization, original RDM electrical timing,
synthesis or MiSTer fit. Existing boundary-model and power-on-state limits
remain as documented for the preceding diagnostics.
