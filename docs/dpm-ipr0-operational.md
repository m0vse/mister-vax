# IPR0 Scratchpad Operational Test

`python3 scripts/run_ipr0_diagnostic.py` executes original ECKAB V09.01
**diagnostic 00B** against `ka750_dpm`. It completes **12 monitor instructions,
four actual DPM microinstructions and one successful original comparison**.

| Address | Original operation | Observed behavior |
| --- | --- | --- |
| 1800 | NOP | Begin the sequence |
| 1801 | R[20]←RDM | WD/WBUS=33333333; write IPR bank, address0 |
| 1802 | RDM←R[20] | Active-low RBUS=CCCCCCCC; ALP/WBUS/WH=33333333 |
| 1803 | NOP, STOP CLOCK | SAC stops; RDM trace address is 1803 |

`20` is hexadecimal RSRC: IPR bank, slot0. The original four micro-words and
control-file bytes are preserved. The interpreter uses the existing WD/MMIO,
DCS loading, FETCH, BURST and original comparison paths shared with
[00A](dpm-scratchpad-operational.md). No host-side storage preload or expected
value is substituted for a hardware observation.

## Source checks

No new RTL correction was required. This uses the previously corrected MIC
GEN DEST INH input and functional RDM WBUSDR boundary from 00A.

Sources checked:

- [ECKAB diagnostic listing](https://bitsavers.trailing-edge.com/pdf/dec/vax/microfiche/750/ECKAB-9.2__11-750_DPM___MICRO_DIAG__EP-ECKAB-DL-9.2__JUN_1987_bw.pdf#page=92),
  PDF pp.92–93, source lines 1603–1683: IPR0 test algorithm, WD pattern,
  R[20] write/read micro-words and expected 33333333. This is V09.01 source
  within the V09.02 fiche collection.
- [KA750 original print set](https://pbx.sh/files/comet/MP01024_KA750_Field_Maintenance_Print_Set_Apr85a.pdf#page=19),
  PDF p.19, **DPM01**: IPR low-nibble SRAM E100 receives WBUS/RSPA/SPW,
  has its separate RCS IPR select, and drives active-low RBUS into ALP E98.
  It shares address/data/write signals with the independently selected
  RTMP and GPR banks. DPM02–08 continue the other data slices.
  PDF p.29, **DPM11 E85 SPA**: separate RCS TMP, GPR and IPR outputs,
  RSPA address outputs and E63/E75 write-enable gating.
- [SPA/DC616 reference](https://pbx.sh/files/comet/EK-GA750-RM-001/EK-GA750-RM-001-SPA-DC616.pdf#page=11),
  printed pp.309–311 (PDF pp.11–13), Tables 6–9: IPR addressing, IPR-only
  read selection and IPR write selection without selecting RTMP. These
  agree with the RTL's `sparspadec` and `spawrovr` paths.
- Pinned `comet-microcode/DEFIN.MIC`, RSRC bits39:34: RTMP=0–15,
  GPR=16–31, IPR=32–47, with encoding20 naming the first IPR location.

## Storage and bank-isolation observations

The testbench reads all eight actual IPR0 SRAM nibble arrays and records
write address, all four byte-write enables, WBUS data and all four bank
selects at the write edge. It separately counts writes to IPR, RTMP, GPR and
MTMP. At the WH capture edge it records the read address and bank selects,
alongside the existing actual ALP/RBUS/WBUS observations.

The baseline must show exactly one IPR write to slot0, all byte writes enabled,
only IPR selected during write and read, IPR0=33333333 and no writes to the
other banks. RTMP0, GPR0 and MTMP0 remain at their upstream simulated initial
values. Unknown selected observations remain errors.

This is stronger than the tape comparison alone: a negative module regression
forces GPR selected alongside IPR. The original comparison still passes with
33333333, but the additional storage/bank check rejects the unwanted GPR write.
That check is reported as a bank-isolation regression, not an original-tape
fault detection.

## Fault regression and CI

The runner detects **70 faults through the original comparison**:

- 32 WD-drive stuck-bit faults, one effective polarity per bit of the fixed
  pattern. Each must propagate through actual IPR0 storage to WH as exactly
  the injected one-bit error, with the other banks unwritten.
- 32 WBUS capture-boundary stuck-bit faults, one effective polarity per bit.
- Disabled WD drive, asserted destination inhibit, disabled scratchpad write,
  disabled scratchpad read, disabled WH capture and disabled IPR bank select.

Unit regressions check preserved source micro-words/control bytes, actual
IPR0 write/read and other-bank isolation, a WD bit fault stored in IPR0 before
the original comparison, and the extra-selected-GPR case above.

The `dpm-diagnostics` CI job runs diagnostics 003–00D and uploads
`reports/diagnostics/ipr0-operational/`: original comparisons, loaded DCS words,
monitor and hardware traces, physical storage/write and read-select snapshots,
RBUS/WBUS observations and all 70 comparison-based fault detections.

This establishes IPR0 operation for the original single pattern. It does not
establish all IPR locations/data patterns, all SPA/ALK behavior, full CPU
initialization, original RDM electrical timing, synthesis or MiSTer fit.
Unwritten SRAM retains upstream's unverified zero-filled simulation start;
this test's successful IPR read follows the observed real write.
