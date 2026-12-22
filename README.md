# MiSTer VAX hardware investigation

Recreate original VAX hardware in FPGA logic, with machine-specific microcode and peripherals. First target: KA750 / VAX-11/750 COMET on DE10-Nano / MiSTer. The build harness selects a machine profile; **only KA750 is implemented so far**.

This is an experimental elaboration baseline, not a working VAX core or MiSTer bitstream. DPM, MIC and CCS compile with the downstream overlay. Missing firmware and system integration still prevent booting. One ADK state-latch reconstruction remains inferred; a passing build does not resolve it.

```sh
git clone --recurse-submodules https://github.com/m0vse/mister-vax.git
cd mister-vax
python3 scripts/audit.py
python3 -m unittest discover -s tests -v
# Requires Icarus Verilog and Python 3:
python3 scripts/build.py --model ka750
python3 scripts/test_rtl.py
# Original TU58 WBUS diagnostic against the RDM register RTL:
python3 scripts/inspect_media.py --fetch
python3 scripts/run_wbus_diagnostic.py
# Original CPU Clock diagnostic against the actual DPM top level:
python3 scripts/run_clock_diagnostic.py
python3 scripts/run_step_diagnostic.py
python3 scripts/run_control_store_diagnostic.py
python3 scripts/run_long_literal_diagnostic.py
python3 scripts/run_literal_integrity_diagnostic.py
python3 scripts/run_opcode_diagnostic.py
python3 scripts/run_scratchpad_diagnostic.py
python3 scripts/run_ipr0_diagnostic.py
python3 scripts/run_q_diagnostic.py
python3 scripts/run_d_diagnostic.py
```

Pinned upstream submodules are unchanged. `scripts/prepare.py` creates `build/ka750/rtl`, applies documented mechanical corrections, restores constants from the pinned DEC machine definition, and adds the component/sequencer overlay. Rebuilds replace only that generated directory. Logs, compiled simulation objects and a machine-readable summary appear in `reports/ka750/`.

CI builds each board separately and runs component and sequencer regressions. It also executes the original six-pattern WBUS diagnostic against the functional RDM register RTL and checks all 64 individual stuck-bit faults. The CPU Clock diagnostic runs against the actual DPM top level, checking halt, DC LOW restart and visibility signals, with four injected faults. Single Tick and Step runs on the same DPM, with measured pulse counts and five injected faults. Control Store Bus Integrity exercises all five original subtests and detects 166 injected bus faults. The Long Literal to WBUS test executes its four original micro-words on the DPM and checks the captured data. Long Literal Data Integrity repeats the sequence with all six original patterns and checks 130 data/control faults, including all 64 literal-storage stuck-bit cases. Diagnostic 009 checks all six original ALK/ALP RBUS-to-WBUS opcodes, observes the actual decode signals and detects 40 injected faults. Diagnostic 00A writes and reads the actual RTMP0 SRAM, checking 69 injected faults. Diagnostic 00B checks actual IPR0 storage and bank isolation, with 70 comparison-based fault detections. Diagnostic 00C checks six Q-register patterns through three read opcodes, with 132 fault detections. Diagnostic 00D checks three patterns through actual D and Q storage to WBUS, with 134 fault detections. Artifacts are uploaded even if a build fails. A green source audit means the inventory ran, not that firmware is complete. Elaboration and these regressions do not demonstrate CPU self-test, synthesis, timing closure, or FPGA fit.

- [RTL fixes, evidence and remaining uncertainty](docs/rtl-build.md)
- [Firmware recovery, original diagnostic tapes and remaining blockers](docs/firmware-recovery.md)
- [WBUS diagnostic execution and RDM interface scope](docs/rdm-wbus.md)
- [CPU Clock diagnostic against the DPM](docs/dpm-clock.md)
- [Single Tick and Step diagnostic and SAC correction](docs/dpm-step.md)
- [Control Store Bus Integrity and DPM parity correction](docs/dpm-control-store.md)
- [Long Literal to WBUS microcode execution](docs/dpm-long-literal.md)
- [Long Literal Data Integrity and ALP bypass correction](docs/dpm-literal-integrity.md)
- [ALK/ALP opcode decode diagnostic](docs/dpm-opcode-decode.md)
- [RTMP0 scratchpad operational diagnostic and MIC input correction](docs/dpm-scratchpad-operational.md)
- [IPR0 scratchpad operational diagnostic and bank isolation](docs/dpm-ipr0-operational.md)
- [Q register integrity and read-path diagnostic](docs/dpm-q-register.md)
- [D register data diagnostic and D-to-Q path](docs/dpm-d-register.md)
- [Original-source index](docs/sources.md)
- [Initial feasibility findings](docs/feasibility.md)
- [Model roadmap and other implementations](docs/models.md)

Upstream licensing and redistribution permissions remain to be established for derived firmware/RTL releases. Upstream commits are referenced as submodules; their contents are not relicensed here.
