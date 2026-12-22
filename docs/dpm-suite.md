# Full DPM diagnostic catalog and unattended sweep

The hash-verified ECKAB V09.01 tape contains **232 diagnostics (001–0E8)**.
The dedicated runners cover 003–00D (11 tests). The batch runner now requires
**25 more original tests to pass on actual `ka750_dpm`**, including 002,
bringing required CI coverage to **36 diagnostics**.

```sh
python3 scripts/run_remaining_diagnostics.py --verify
# Reproduce selected entries, using hexadecimal test numbers:
python3 scripts/run_remaining_diagnostics.py --verify --tests 002 01E 05D 062
```

The default sweep accounts for all 221 entries outside the dedicated runners.
It compiles the real DPM once, starts a fresh simulation for each attempted
test, executes only documented monitor operand forms, retains original
comparisons and records the first failure or blocker. It never treats an
unsupported operation, unknown selected bit, timeout or failed comparison as
a pass.

## Current outcome

| Status among the 221 remaining entries | Count |
| --- | ---: |
| Required passes, each with an original-comparison negative check | 25 |
| RTEMP or cache preload prerequisites not available | 137 |
| Execution failures, including incomplete initialization/clock/branch support | 38 |
| Unsupported monitor operand/instruction forms | 11 |
| Original comparisons still fail in this fixture | 7 |
| Selected data remain unknown | 3 |

Thus **196 diagnostics still do not pass**. CI green means the 36 required
passes and the regression suite succeeded, **not that the complete catalog
passed**. The JSON report explicitly sets `all_remaining_passed: false`.

Cache/CMI preloads require hardware outside the present DPM fixture. RTEMP
preloads also need the original monitor's complete initialization and preload
sequencing; the runner does not silently write the simulator's SRAM arrays.
Original DCS-only preloads are supported through the real RDM MMIO model.
Tests requiring PCS, the base CPU ROM, complete MIC/UBI/CCS interaction,
console/TU58/timer/interrupt behavior or FPA integration have further system
prerequisites. No missing board is replaced with expected-value responses.

The seven comparison failures are 01D (ALU functions), 030 (ALK test 5),
063 (BCD-to-numeric conversion), 06B (prefetch incrementer), 0B7/0B8
(WCTRL status/step-counter functions) and 0DC (CCS parity). The selected-data
unknowns are 020 (default MTEMP write), 038 (rotator latch interaction) and
060 (find-most-significant-bit). These are failures in the current fixture;
not all have been isolated to a specific RTL defect. Every remaining entry
has its own title, status, reason and available execution evidence in the
CI artifact.

## Required new passes

| Test | Original title | Comparisons | Microinstructions |
| --- | --- | ---: | ---: |
| 002 | Test Control Store Address Bus Integrity | 5 | 0 |
| 00E | RTEMP Scratchpad Data Integrity | 6 | 36 |
| 00F | GPR Scratchpad Data Integrity | 6 | 36 |
| 010 | IPR Scratchpad Data Integrity | 6 | 36 |
| 011 | R Scratchpad Chip Select Test | 4 | 44 |
| 013 | RTEMP,GPR,IPR Scratchpad Address Integrity Test | 60 | 540 |
| 015 | RTEMP Scratchpad Byte Write,Word Write,Longword Write Test | 3 | 27 |
| 016 | M Scratchpad Basic Operational Test | 1 | 5 |
| 017 | M Scratchpad Data Integrity Test | 6 | 36 |
| 018 | M Scratchpad Address Integrity Test | 20 | 160 |
| 019 | MTEMP to RTEMP Cross Write Test | 1 | 10 |
| 01A | RTEMP to MTEMP Cross Write Test | 1 | 10 |
| 01E | RNUM Register Data Integrity Test | 3 | 15 |
| 022 | SPA Gate Array Test #1 | 1 | 21 |
| 023 | SPA Gate Array Test #2 | 1 | 17 |
| 024 | SPA Gate Array Test #3 | 6 | 102 |
| 025 | SPA Gate Array Test #4 | 5 | 95 |
| 026 | SPA Gate Array Test #5 | 4 | 68 |
| 027 | SPA Gate Array Test #6 | 3 | 45 |
| 028 | ALU LOOP Flag Test | 3 | 12 |
| 036 | Rotator Test  4 PLATCH 4:3 gets WBUS 1:0 Test | 6 | 30 |
| 037 | Rotator Test  5 PLATCH writes to SBUS when SLATCH gets WBUS Test | 6 | 30 |
| 05D | Rotator Test 43 Unpack Floating Point Fraction Test | 7 | 36 |
| 05E | Rotator Test 44 Pack Floating Point Number Test | 7 | 36 |
| 062 | Rotator Test 48 Convert Numeric to BCD Test | 7 | 36 |

The pass manifest is [`firmware/dpm-suite.json`](../firmware/dpm-suite.json).
CI checks each title, instruction count, comparison count and actual hardware
trace count against that committed manifest. Each new pass must also detect
an injected fault through an original tape comparison: a CS-address bit fault
for 002, or a selected WBUS capture bit stuck opposite the first expected
comparison bit. Unknown results never count as successful fault detection.

## Corrections and original evidence

All repairs apply only to the generated build copy; pinned upstream submodules
remain unchanged.

- **LOAD_FIELD complement mode.** The [ECKAA monitor listing](https://bitsavers.trailing-edge.com/pdf/dec/vax/microfiche/750/ECKAA-8.7__VAX_11-750__UDIAG_MONITOR__EP-ECKAA-DL-8.7__JUL_1986_bw.pdf#page=203),
  PDF p.203, source lines 7921–7933, branches with `JM` for a negative flag.
  Flag FF skips complement; flag 00 complements four source bytes before
  field insertion. The existing FF form remains unchanged. This supports
  later original RNUM/SPA/ALU operand forms.
- **SPA WBUS readback.** The [SPA/DC616 reference](https://pbx.sh/files/comet/EK-GA750-RM-001/EK-GA750-RM-001-SPA-DC616.pdf#page=6),
  printed p.304, section 2.3.13, specifies MSRC-only readback of RNUM,
  `0'RBSP`, and the RBS-size amount 1/2/4/8. The upstream output was tied to
  1111. These readback functions are now implemented. WB←RBSP no longer
  erroneously acts as a pointer-load/increment request. Test 01E now passes.
- **SRM extraction and conversions.** The [SRM/DC613 reference](https://pbx.sh/files/comet/EK-GA750-RM-001/EK-GA750-RM-001-SRM-DC613.pdf#page=8),
  Table 3, printed pp.335/337 (PDF pp.8/10), specifies R/R extraction from
  RBUS rather than MBUS, the ID3 forced bit for FP FRACT/BCD SWAP, and mixed
  RBUS/MBUS pin mappings for CVTPN/CVTNP. The generated model corrects the
  wrong RR source and forced-bit logic, uses latched inputs with complete
  combinational sensitivity, and implements the missing conversion mappings.
  The original 05D fraction test and 062 numeric-to-BCD test now pass; 063
  still has a failing comparison, which remains reported.
- **74S189 scratchpad RAM.** The [original 74S/74LS189 datasheet](https://robu.in/wp-content/uploads/2021/10/74ls189-ic-datasheet.pdf#page=2),
  function table and write timing: writes occur while selected and write
  enabled, final data must be observed, read output is inverted, and output
  is disabled in write mode. The upstream model ignored address/data changes
  during a write and drove read data while writing. The generated model now
  observes the full write window and releases the output during writes,
  following the existing logic-1-as-released simulation convention. Initial
  storage remains the upstream zero-filled assumption. DPM01 in the
  [KA750 print set](https://pbx.sh/files/comet/MP01024_KA750_Field_Maintenance_Print_Set_Apr85a.pdf#page=19)
  identifies the SRAMs and their WBUS/RSPA/SPW/chip-select connections.
- **Live CS-address readback.** Diagnostic 002's original F824/F825 masked
  comparisons read the actual resolved 14-bit CS-address bus. Those RDM
  addresses are now connected. The unimplemented upper two bits remain X;
  a binary four-state transport preserves the known address bits without
  fabricating the unknown bits. Selecting the unknown bits still fails.

## Regression and scope

Individual module tests cover 12,288 SRM function/source/ID/shift cases,
SPA readback and pointer preservation, and 74S189 write/data/address/output
behavior. Each module regression must fail with the upstream implementation.
Original catalog regressions also cover a 540-microinstruction address test,
DCS-only preload tests, the repaired RNUM and fraction/conversion paths, and
partial-known CS-address reads.

The batch drains its bounded 256-entry trace only while the actual CPU is
stopped and retains the complete per-test trace (up to 20,000 instructions).
It checks the final executed microaddress against the requested stored STOP;
it does not manufacture a trap or clock pulse from a Python loop index.
Repeated initialization and more involved branch/trap forms still expose
known fixture limitations; those remain explicit execution failures.

The separate `remaining-diagnostics` CI job enforces the manifest and uploads
`remaining-dpm-diagnostics`, containing `execution.json`, per-test reports,
transactions, traces, first-failure reasons and negative-check results.
The existing dedicated diagnostic job remains independently required.

These are original diagnostic comparisons against the actual DPM within the
documented functional boundaries. They do not establish complete monitor
execution, original RDM electrical timing, all chip functions, CPU self-test,
OS boot, synthesis or MiSTer fit.
