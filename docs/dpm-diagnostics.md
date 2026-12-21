# Original DPM diagnostic bring-up

CI validates all 232 overlays in the original `BE-S029O-DE` TU58's
`ECKAB.EXE` V09.01 and publishes `dpm-diagnostics.json` alongside the extracted
firmware. **This command performs media/format validation.** The separate
`dpm-diagnostics` job executes test 003 against the RDM WBUS RTL fixture and tests 004/005
against the actual DPM top level. See [WBUS](rdm-wbus.md),
[CPU Clock](dpm-clock.md) and [Single Tick and Step](dpm-step.md) for limits.
The report explicitly records `execution.status: not-run` and
`hardware_pass: false`. No unsupported hardware operation is treated as a no-op.

## Source evidence

The original [ECKAA V08.07 monitor listing](https://bitsavers.trailing-edge.com/pdf/dec/vax/microfiche/750/ECKAA-8.7__VAX_11-750__UDIAG_MONITOR__EP-ECKAA-DL-8.7__JUL_1986_bw.pdf)
is an 8085 program resident in the Remote Diagnostic Module (RDM). Its overview
(PDF p.5) describes operation independent of CPU-resident microcode. The tape
contains monitor V08.05, so newer source must be checked against the tape;
source and binary are not assumed identical.

Checked source sections:

- READ_OVERLAY, source lines 3131 onward, PDF pp.90–95: record directory and
  register/control-store preloads.
- INSTR_TABLE, source lines 1804–1832, PDF p.55: decimal opcode offsets.
  The table jumps from 36 to 42; 38 and 40 are deliberately unsupported.
- OP_CODE_DISPATCH, source lines 5728 onward, PDF pp.153–155: opcode byte,
  argument-count byte and up to 16 argument bytes.
- LOAD_REGISTER, source lines 6515 onward, PDF pp.171–172: writes to the
  memory-mapped RDM interface, including special handling of front-panel bits.

These are source listing references, not a claim of completed schematic
verification of a new RDM model. The [RDM operating manual](https://manx-docs.org/collections/hcps/kc750rm2.pdf)
and original RDM schematics are needed for that model's register effects,
clock edges and control-file wiring.

## Recovered tape layout

The module header contains identifier 2, a little-endian test count, a counted
ASCII version and one byte of 128-byte record count per test. Its directory
occupies two records. Overlays can include RTEMP and cache longwords followed
by 11-byte diagnostic control-store words (80 data bits plus control file).
A preload count of FF means absent. Overlay record totals, bounds, printable
titles and the first NEW_TEST identity are all checked. The logical module
ends at byte 146688; the remaining file allocation is zero padding.

A diagnostic control-store word is kept in original byte order. It is **not**
yet converted into the CCS ROM bit layout: that conversion needs the monitor's
WRITE_DCS wiring checked against the original hardware.

Test 3, “Wbus Data Integrity,” is the initial execution target. The report
decodes its instruction prefix through the first SKIP, including the five
LOAD_REG operations and COMPARE_REG. It deliberately stops before inline
pattern data; a linear disassembler would mistake this data for instructions.

## Execution beyond test 003

The WBUS register subset and host interpreter now execute test 003 in CI,
including all 64 individual stuck-bit fault checks. RDM circuit-level capture
timing and complete CPU initialization remain unverified. A passing RDM
bus-loopback test must not be described as a passing DPM.
Test 004 now verifies CPU clock halt and DC LOW restart through the DPM.
Test 005 now checks single tick/step and M CLOCK-driven address capture.
Subsequent tests need diagnostic control-store loading and broader visibility support. Test 1 also probes/initializes PCS, so it cannot simply
be assumed to pass with only the DPM instantiated.

Local reproduction:

```sh
python3 scripts/inspect_media.py --fetch
python3 scripts/inspect_diagnostics.py
python3 scripts/run_wbus_diagnostic.py
python3 scripts/run_clock_diagnostic.py
python3 scripts/run_step_diagnostic.py
python3 -m unittest discover -s tests -v
```
