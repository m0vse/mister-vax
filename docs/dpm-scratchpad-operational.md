# RTMP0 Scratchpad Operational Test

`python3 scripts/run_scratchpad_diagnostic.py` executes original ECKAB V09.01
**diagnostic 00A** against `ka750_dpm`. It completes **12 monitor instructions,
four actual DPM microinstructions and one successful original comparison**.

The preserved sequence executes at DCS addresses 1800–1803:

| Address | Original operation | Observed behavior |
| --- | --- | --- |
| 1800 | NOP | Begin the sequence |
| 1801 | R[0]←RDM | WD drives 33333333; actual SRAM write pins select RTMP0 |
| 1802 | RDM←R[0] | Active-low RBUS=CCCCCCCC; ALP/WBUS/WH=33333333 |
| 1803 | NOP, STOP CLOCK | Real SAC stops; RDM trace address is 1803 |

The runner loads WD through F82C–F82F and the four original DCS records through
F800/F801. It does not preload scratchpad storage or compute received data
from the expected pattern. Additional observations inspect all eight physical
RTMP0 nibble arrays, the actual write address/enables/WBUS data, and the DPM
read path at the WH capture edge.

## Fix checked against original drawings

The initial run returned 00000000. WBUS correctly carried 33333333 during the
write microcycle, but D CLK ENABLE stayed low and no scratchpad write occurred.
The SAC's GEN DEST INH L input was floating: the DPM and MSID hierarchy
boundaries incorrectly declared this external MIC signal as an output, and
the fixture had no MIC boundary drive for it.

The [KA750 print set](https://pbx.sh/files/comet/MP01024_KA750_Field_Maintenance_Print_Set_Apr85a.pdf#page=35),
PDF p.35, **DPM17 E69**, shows **MIC07 GEN DEST INH L arriving at connector B18
and SAC DINH pin29**. It is an input to the DPM, not a DPM-generated signal.
`prepare.py` corrects both `dpath.v` and `msid.v` declarations to inputs in the
generated build copy. The fixture supplies inactive HIGH for the absent MIC;
a negative regression asserts LOW and verifies that writes are inhibited.
Pinned upstream sources remain unchanged.

The same print set verifies the downstream path:

- **DPM17**, PDF p.35: SAC DKEN and memory-stall gating produce D CLK ENABLE.
- **DPM11**, PDF p.29: E63/E75 combine byte/word/long write enables, BASE CLOCK
  and D CLK ENABLE; SPA E85 supplies RSPA and RCS TMP.
- **DPM01**, PDF p.19: RTMP low nibble SRAM E99 receives WBUS, RSPA, SPW and
  RCS TMP, and drives active-low RBUS into ALP E98. The remaining slices
  follow DPM02–08.

The correction restores the documented external input connection. SRAM
behavior, initialization and SAC equations were not changed for this test.
A missing-boundary simulation regression reproduces the original no-write
result; it is not counted as a physical floating-pin fault guarantee. Port
checks also prevent output declarations and implicit inout coercion returning.

## RDM boundary added

The existing byte-write WD register model is now connected to the DPM fixture.
The control-file adapter implements **bit5 WBUSDR** from the latched CF; it
releases WD when that order ends or CLEAR CF is asserted. The fixture resolves
the WD and DPM WBUS drivers using the project's existing logic-1-as-released
convention, feeds that bus into the actual DPM, and captures WH independently.

Sources checked:

- [ECKAB original diagnostic listing](https://bitsavers.trailing-edge.com/pdf/dec/vax/microfiche/750/ECKAB-9.2__11-750_DPM___MICRO_DIAG__EP-ECKAB-DL-9.2__JUN_1987_bw.pdf#page=90),
  PDF pp.90–91, source lines 1521–1601: algorithm, WD load, all four original
  micro-words and expected 33333333. CF57 enables WD for the write;
  CF67 captures WBUS for the read; CF73 stops the clock.
- [ECKAA original monitor listing](https://bitsavers.trailing-edge.com/pdf/dec/vax/microfiche/750/ECKAA-8.7__VAX_11-750__UDIAG_MONITOR__EP-ECKAA-DL-8.7__JUL_1986_bw.pdf#page=13),
  PDF p.13, operating instructions p.11: CF bit4 HRWBUS strobes WH and
  bit5 WBUSDR enables WD onto WBUS. Register addressing and byte order use
  the previously checked [RDM WBUS subset](rdm-wbus.md).

The RDM remains a functional boundary model. Original RDM circuit-level
clock timing and complete monitor CPU initialization remain unverified.

## Regression and CI

The original comparison detects **69 injected faults**:

- 32 WD-drive stuck-bit faults, one opposite polarity per bit of 33333333.
  Each must appear in the actual RTMP0 SRAM and then reach WH as the exact
  one-bit error. The original WD register remains unchanged.
- 32 WBUS capture-boundary stuck-bit faults, again one effective polarity
  per bit of this fixed pattern.
- Disabled WD drive, asserted destination inhibit, disabled scratchpad write,
  disabled scratchpad read and disabled WH capture.

Only known received data rejected by the tape comparison counts as detection;
unknown selected values and unrelated failures remain errors. Unit/module
checks verify preserved original micro-words, physical storage/write-pin
observations, write inhibition, a WD fault stored before comparison, and
latched CF WBUSDR enable/release/CLEAR behavior.

The CI job runs diagnostics 003–00C and uploads
`reports/diagnostics/scratchpad-operational/`: original comparisons, DCS words,
monitor/hardware traces, physical storage/write observations, capture-edge
RBUS/WBUS observations and fault results.

This test establishes RTMP0 write/read operation for one original pattern.
It does not establish all scratchpad addresses, all data patterns, full SPA/ALK
operation, whole-CPU self-test, synthesis or MiSTer fit. The upstream SRAM's
zero-filled power-on state remains an unverified initialization assumption;
this test's successful read must follow the observed real write.
