# KA750 elaboration recovery

The pinned upstream revision is `04d7e9fc0dac8563b4662657d8c2d049309cec57`.
All downstream work is applied to a generated copy; the original submodule is unchanged.

## What failed and what changed

| Failure | Correction | Evidence / limit |
| --- | --- | --- |
| Sized literals such as `2'b__00` fail parsing | Remove digit separators and redundant leading zeros from known literals; retain explicit zero padding before X/Z | Verilog lexical correction. Four-state value preservation checked across the original source, including unknown-fill edge cases |
| Names referenced before their explicit declarations | Hoist module-level declarations, expressing wire initializers as continuous assignments at their original sites | No logic equation, register initialization, polarity or clock edge changed. Includes CCS, SAC and MIC files |
| 19 undefined SPA micro-order constants | Recover MSRC/RSRC encodings directly from pinned `comet-microcode/DEFIN.MIC` | MSRC and RSRC sections, plus SPA manual tables (see below). Build fails if a required definition is absent |
| Missing `ram_85S68` | Add 16x4 edge-written RAM with a transparent/holding output latch and independent output disable | DPM13, E36/E37, and DPM14 E38/E39; National DM85S68 truth table |
| Missing `ram_93421`, `ram_93422`, `ram_93425` | Add level-sensitive 256x1 inverting, 256x4 non-inverting, and 1024x1 non-inverting SRAM models | Original Fairchild datasheets; disabled and write-mode outputs follow upstream's logic-1-as-high-Z convention |
| SAC delayed clock-control register never updated | Sample CLK CTRL at the falling BASE CLOCK edge, alongside the HALT state update | DC617 reference pp.291–293, SAC Table 4; module regression fails without the update; see [single tick/step](dpm-step.md) |
| Missing CS HNEXT PAR inversion in DPM parity | Invert the input before the final group B parity stage | DPM20 Q4 transistor between connector A10 and E12 D3; [parity regression](dpm-control-store.md) fails without it |
| BCD adjust competes with BMUX bypass for data-move opcodes | Inhibit BCD-adjust selection while DMOVE is active | Original ALPCTL function chart D-BD-L0002-0-27; 8,192-case ALP regression fails without the repair; see [literal-storage probe](dpm-literal-integrity.md) |
| GEN DEST INH L declared as a DPM/MSID output | Correct both ports to inputs and supply the inactive MIC boundary in the fixture | DPM17 E69 DINH pin29, connector B18 from MIC07; see [RTMP0 operational test](dpm-scratchpad-operational.md) |
| SPA WBUS output tied to a placeholder | Implement documented RNUM/RBSP/RBS-size readback | SPA reference p.304; module removal regression and original 01E pass |
| SRM wrong RR source, missing forced bits and conversion outputs | Restore Table 3 data and ID mappings and latched-input sensitivity | SRM reference pp.335/337; 12,288 module cases and original 05D/062 passes |
| 74S189 ignores write-window data/address changes and drives during writes | Observe asynchronous write inputs and disable output in write mode | Original 74S189 datasheet; module regression fails without the correction |
| Missing `sn74s182` | Add carry-lookahead model with active-low group inputs and positive carry signals | TI SDLS206 pin definitions and truth tables |
| Missing `cycseq.vh` | Reconstruct separate ADK, CAK, CMK and PRK sequencer variants | Original chip reference equations, with the experimental boundaries below |

The missing include was not found in the upstream Git history. No constant-zero dummy modules or empty include were used. The ROM image `rom/ucode.hex` remains missing and is never replaced with invented firmware. Compiling CCS does not load its ROM.

## Source checks actually performed

Scans were downloaded and relevant pages rendered and visually inspected. The user-provided [resource collection](https://pbx.sh/v750resources/) supplies the DEC sources.

- [1985 KA750 print set](https://pbx.sh/files/comet/MP01024_KA750_Field_Maintenance_Print_Set_Apr85a.pdf), PDF page 31, drawing D-CS-L0002-0-13 (DPM13): 85S68 E36/E37 address, data, output-store, output-enable and MCLK wiring. This establishes how the register file is used; chip timing comes from the datasheet.
- [National 1987 RAM databook](https://bitsavers.trailing-edge.com/components/national/_dataBooks/1987_National_Random_Access_Memory_Databook.pdf), printed p.2-20, PDF p.49: DM85S68 truth table. Writes occur on rising CLK when WE is low. OS high permits reading; OS low retains output. OD affects output drive independently.
- [Fairchild 93421](https://ftpmirror.your.org/pub/misc/bitsavers/components/fairchild/_dataBooks/1977_Fairchild_Bipolar_Memory_Data_Book.pdf#page=199), printed p.7-96: all three selects low; inverted read data; output disabled during writes.
- [Fairchild 1983 memory databook](https://manuals.plus/m/bef05462d5c77bdd58d58e664aee4b849563eb917deed5cb4f71e6207c542171), 93422 pp.4-23–25 and 93425 pp.4-35–36: sizes, select/OE polarity, non-inverting read, level-sensitive write. Inspected extracted functional descriptions and truth tables.
- [TI SN74S182, SDLS206](https://www.ti.com/lit/ds/symlink/sn54s182.pdf), pp.1–2: active-low generate/propagate pins and carry truth tables.
- [SPA/DC616](https://pbx.sh/files/comet/EK-GA750-RM-001/EK-GA750-RM-001-SPA-DC616.pdf): RNUM behaviour (printed p.305), first-half scratchpad controls, and long-literal behaviour; numeric encodings recovered from `DEFIN.MIC` MSRC/RSRC sections.
- [ADK/DC626](https://pbx.sh/files/comet/EK-GA750-RM-001/EK-GA750-RM-001-ADK-DC626.pdf), printed pp.28,30: prefetch delay clear includes processor initialization, address-enable JK inputs, request gating, delayed enable and invalidation equations.
- [PRK/DC624](https://pbx.sh/files/comet/EK-GA750-RM-001/EK-GA750-RM-001-PRK-DC624.pdf), printed pp.275–277: request is not gated identically to ADK/CAK; address-enable J additionally checks cycle-in-progress. Cycle-state RS latch resets on status completion.
- [CAK/DC627](https://pbx.sh/files/comet/EK-GA750-RM-001/EK-GA750-RM-001-CAK-DC627.pdf), printed pp.79–83: request gating, cycle-state reset (includes processor initialization), prefetch and invalidation state.
- [CMK/DC623](https://pbx.sh/files/comet/EK-GA750-RM-001/EK-GA750-RM-001-CMK-DC623.pdf), printed pp.120,126–127: prefetch-cycle is latched during address enable, not the preset flip-flop used in other chips. Requests are inhibited by BUSY and CMI IN PROG. Delayed address enable has no asynchronous preset.

Board prints do not expose internal gate-array circuitry. The gate-array reference is therefore the more direct source for those equations.

## Explicit unresolved inference

The supplied ADK section uses `CYC IN PROG` in its equations but does not explicitly define that state latch in the reviewed pages. The overlay currently sets it on address enable and resets it on status completion, following the PRK convention. This is an inference, **not an independently verified ADK netlist**. It is called out in the machine profile, build output and JSON artifact. An ADK gate-level source, a silicon-derived netlist or original-hardware traces are needed before claiming faithful behaviour.

**06B functional adaptations:** new address requests wait for STATUS VALID
to become inactive, and CMK lookahead status is held across its flip-flop
handoff to avoid a zero-delay asynchronous-clear glitch. These are conservative
simulation/FPGA modeling choices, not recovered DEC propagation timing. The
request qualification is additional to the printed equations. See the
[06B evidence and removal regression](dpm-prefetch.md).

The reconstructed sequencer as a whole still needs system-level differential/diagnostic validation. Tests establish selected documented transitions, not full cycle accuracy or equivalence to original silicon. Registers in the reconstructed sequencer start at zero, consistent with surrounding upstream simulation models; exact power-on state is not validated. The RAM models leave unwritten storage unknown. Models are zero-delay and do not model electrical contention or analog timing.

## Validation

- Icarus elaboration of DPM, MIC and CCS, each with its own source list.
- Four-state literal-preservation checks across the upstream source.
- Register-file addressing, write-edge/enable, output hold, overwrite while held, and independent output disable.
- All SRAM addresses, polarity, level-sensitive data changes, output enable and deselected write inhibition.
- Exhaustive 512-combination carry-generator check against independent ripple carry.
- Four sequencer variants in one compilation unit (checks selector macro isolation), request/address-enable transitions, DMA invalidation, CMK busy/in-progress gating, and asynchronous prefetch clear.

Remaining warnings are retained in artifacts. They include oversized upstream hex constants, repeated macro names and other upstream source warnings. These are not treated as proof of correct wiring. Further changes should be checked against the relevant schematic/chip definition rather than silencing diagnostics.

Original tape diagnostics 003–00D now cover the WBUS fixture, DPM clock/parity paths and limited microcode execution. No whole-CPU self-test, firmware assembly, OS boot, synthesis or MiSTer fit is claimed.

The [full catalog sweep](dpm-suite.md) adds 31 required original passes and records all remaining blockers/failures.

## Arithmetic, WCTRL and board-selection regressions

The [seven-comparison-failure investigation](dpm-comparison-failures.md) adds
ALP/CLA carry and serial-pin repairs, ALK word/fast-clock decoding, PHB writes
and live readback, corrected SRM CVTPN wiring, ADD incrementer carries and CCS
ROM bank selection. All apply to the generated copy. The five completed tape
diagnostics bring required coverage to 42/232. ADD/CCS module tests are not
substitutes for complete diagnostics. [06B now passes](dpm-prefetch.md) with
connected MIC RTL and an explicit functional initialization/timing boundary;
0DC still needs the complete ROM.
