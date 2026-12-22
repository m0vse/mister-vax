# Initial findings — 2026-12-21

This is the historical initial audit. The base ROM is now recovered and the
MiSTer wrapper and Quartus workflow are implemented; see the current
[firmware status](firmware-recovery.md) and [fit investigation](mister-fit.md).
The blockers and capacity estimate below describe the initial checkout.

## Reproducible baseline

- RTL: https://github.com/peterbjornx/comet-rtl at 04d7e9fc0dac8563b4662657d8c2d049309cec57.
- Microcode: https://github.com/peterbjornx/comet-microcode at 8477c7d1dfd9a963277cf35360ba465b93dd3e0b.
- Author's status report: https://pbx.sh/cometrtl/ (2026-12-12). Reports datapath self-test progress and a memory-access deadlock. These results have not been reproduced here.

## Observed blockers

- `src/ccs/ccs.v` reads `rom/ucode.hex`, which is absent.
- The separate microcode project currently contains eight MIC source files, with no supplied build recipe or complete ROM image. Completeness is not established.
- No supplied testbench, system top, Quartus project or CI workflow was found in the checked-out RTL tree.
- RTL includes DPM, MIC and CCS models; no UBI board source directory is present.
- Explicit TODOs include SRM conversion/packing functions, PHB addressing-mode branching, and CLA carry logic. Some relate to the optional accelerator; each needs classification against a base KA750 configuration.
- `FF_RESET_N` in `inc/chipmacros.vh` uses `posedge Clk` despite its name; verify against callers and schematics before changing it.
- CCS contains an 80-bit constant written with only ten hex digits. Verilog zero-extends this value; whether the intended inactive word should instead be all ones needs investigation.
- No Icarus, Verilator, Yosys or Quartus executable was found on the local PATH. Initial elaboration is delegated to Linux CI.

## Capacity estimate, not measured utilization

DEC documents 6144 x 80 bits of control ROM (60 KiB), plus optional 1024 x 80-bit WCS (10 KiB). The current RTL allocates 8192 x 80 bits (80 KiB), before synthesis optimization. These are distinct figures.

The DE10-Nano advertises 110K logic elements and 5570 Kbit embedded memory. Raw control-store capacity appears comfortable, but asynchronous read semantics may prevent efficient block-RAM inference without adaptation. Main memory belongs in external RAM. Logic count, routing and MiSTer overhead remain unmeasured.

The original 320 ns microcycle is encouraging, but is not an FPGA timing guarantee. Board-derived gated clocks, transparent latches, and asynchronous controls need explicit analysis before implementation.

## Original documentation

Collection: https://bitsavers.trailing-edge.com/pdf/dec/vax/750/

- CPU technical description: EK-KA750-TD-002.
- Gate array chip reference: EK-GA750-RM-001.
- Introduction to the COMET Microarchitecture.
- Memory system technical description: EK-MS750-TD-001.
- Unibus interface technical description: EK-UI750-TD-001.
- Revision-98 microcode scan: 0187_CMT098.MCX_750uCod.pdf.
- Magic Book: EK-D5283-SG-002, for revision compatibility.

The scans have been located, not yet exhaustively reviewed or transcribed.

## Next gates

1. Use CI elaboration logs to establish the actual RTL baseline.
2. Inventory microcode regions, encoded words and missing auxiliary inputs; recover a checked ROM image without filling unknown words with invented data.
3. Obtain or reconstruct the system testbench and reproduce the reported datapath self-test.
4. Resolve memory-access progress in simulation.
5. Build a synthesis wrapper retaining observable logic, then obtain Quartus resource and timing reports for 5CSEBA6U23I7.
6. Add MiSTer infrastructure and repeat fit; implement console, memory and storage interfaces.

A full-system fit or working build is not claimed by any initial CI result.

## First CI result

[Run 50893046754](https://github.com/m0vse/mister-vax/actions/runs/50893046754): source audit completed successfully; Icarus elaboration failed with syntax diagnostics. The harness currently feeds all RTL files to each board compilation, so failures are not isolated by board. Language compatibility and source-level issues need separation before interpreting these as functional defects. Detailed logs are attached to the run.

The user supplied a broader [original-source collection](sources.md), including three schematic revisions and patchable control-store schematics. Use these for revision-aware hardware review.
