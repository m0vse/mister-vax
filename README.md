# MiSTer VAX hardware investigation

Recreate original VAX hardware in FPGA logic, with machine-specific microcode and peripherals. First target: KA750 / VAX-11/750 COMET on DE10-Nano / MiSTer. The build harness selects a machine profile; **only KA750 is implemented so far**.

This is an experimental hardware recreation, not a working VAX system. DPM, MIC and CCS compile with the downstream overlay. The physical microcode ROM dump is recovered; system integration still prevents booting. A [MiSTer wrapper and Quartus synthesis/fit workflow](docs/mister-fit.md) now exercise the DE10-Nano target with the standard framework. The default video view includes an [11/750 front panel](docs/front-panel.md), with OSD switches wired to the DPM. MIC request spacing remains experimental; see the [protocol investigation](docs/mic-status-protocol.md).

The [original ROM console](docs/rom-console.md) now runs from power-up
with local keyboard input and a scrolling terminal beneath the panel.
The console starts automatically. At `>>>`, `D/G 0 12345678` and `E/G 0` exercise
the actual CPU register through the unchanged microcode. [CMI main RAM](docs/cmi-main-ram.md)
adds physical-memory deposit/examine and selectable capacities from 128 KB to
14 MB (2 MB default), using MiSTer DDR3. [START and CONTINUE](docs/ram-program-execution.md)
execute a tested MOVL/INCL/HALT program from RAM. The remaining ISA and disk boot remain further work.

The [RH750 boot test](docs/rh750-boot.md) uses CON05 and a read-only RP06 boot sector on DB0.

The optional L0006's [original RDM console](docs/rdm-console.md) now cold-boots
on corrected 8085 RTL in simulation, reaches `RDM>`, and answers `SH/V`.
Its [native TU58 boot regression](docs/rdm-tu58.md) loads the original
ECKAA with `TE/C`, checks the loaded image byte for byte, and reaches `MIC>`
with the DPM RTL attached. Protocol and interrupt regressions run in CI.
The [MiSTer RDM image](docs/mister-rdm.md) integrates that CPU and a
synthesizable TU58 controller, with a labeled cartridge in the panel slot and
a paper-style console. See the [hardware test guide](docs/mister-rdm-guide.md).

```sh
git clone --recurse-submodules https://github.com/m0vse/mister-vax.git
cd mister-vax
python3 scripts/audit.py
python3 -m unittest discover -s tests -v
# Requires Icarus Verilog and Python 3:
python3 scripts/build.py --model ka750
python3 scripts/test_rtl.py
# Original TU58 WBUS diagnostic against the RDM register RTL:
python3 scripts/fetch_cartridges.py --fetch --seed-primary
python3 scripts/inspect_media.py --fetch
python3 scripts/inspect_rom.py --fetch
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
# Sweep every remaining catalog entry; require the 31 reviewed passes:
python3 scripts/run_remaining_diagnostics.py --verify
# Original ROM IN.INIT, then original 06B with/without the experimental guard:
python3 scripts/run_rom_initialization.py
# Original ROM console and actual register deposit/examine:
python3 scripts/run_console_firmware.py
python3 scripts/run_decode_regression.py
python3 scripts/run_console_program.py
# Prepare the MiSTer project and check its connected hardware boundary:
python3 scripts/build_mister.py --fetch --prepare-only --clocked-memory --clocked-state
python3 scripts/check_mister.py
python3 scripts/check_rom_console.py
```

Pinned upstream submodules are unchanged. `scripts/prepare.py` creates `build/ka750/rtl`, applies documented mechanical corrections, restores constants from the pinned DEC machine definition, and adds the component/sequencer overlay. Rebuilds replace only that generated directory. Logs, compiled simulation objects and a machine-readable summary appear in `reports/ka750/`.

CI builds DPM, MIC and CCS separately and runs the original dedicated diagnostics 003–00D. A separate full-catalog sweep enforces 31 additional original passes, for **42 required DPM diagnostics out of 232**. Each new pass has an injected fault detected by its original comparison. The remaining **190 entries are explicitly blocked or failing**, with per-test evidence in CI artifacts; green CI does not mean the full catalog passes. 06B now runs with the actual MIC and explicit bus-executed cache/TB initialization. See the [full catalog report, repairs and limitations](docs/dpm-suite.md).

The separate MiSTer fit now passes analyzed setup/hold/recovery/removal with zero unconstrained clocks and zero combinational loops, in the earlier verified configuration. See the [measured fit and remaining I/O coverage](docs/mister-fit.md). The sampled FPGA configuration passes ROM initialization/06B and forty other diagnostics locally and in CI; SPA 024 retains its documented baseline failure. This does not establish complete CPU self-test, OS boot or hardware validation.

- [Native integer instruction recovery and execution scope](docs/native-integer-instructions.md)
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
- [Independent KA750 RTL replacement roadmap](docs/ka750-independent-rtl.md)

Upstream licensing and redistribution permissions remain to be established for derived firmware/RTL releases. Upstream commits are referenced as submodules; their contents are not relicensed here.
