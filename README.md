# VAX for MiSTer

This repository builds DEC VAX machines from processor, board and device models. Each machine has a profile and its own hardware integration. **VAX-11/750 is the default MiSTer target.** The VAXstation currently runs in RTL simulation.

| Machine | Profile | Processor | What runs today |
| --- | --- | --- | --- |
| [VAX-11/750](#vax-11750) | [vax-11-750](profiles/vax-11-750.json) | [KA750](cpus/ka750) with optional FP750 | [MiSTer FPGA core](mister/README.md) with console, storage, Ethernet and verified VAX/VMS boot |
| [VAXstation 3100 Model 30](#vaxstation-3100-model-30) | [vaxstation-3100-m30](profiles/vaxstation-3100-m30.json) | [CVAX](cpus/cvax) | Microcode assembly, physical control store, POWERUP and early KA42-A firmware in simulation. No RBF or graphical console yet |

## Choose a model

For a physical system, start with [VAX-11/750 setup](#getting-started). For development, run these checks from the repository root with Python 3, Icarus Verilog and Verilator. They use synthetic inputs and need no DEC media.

```sh
make test lint        # VAX-11/750 and shared checks
make cvax-seq-test    # CVAX sequencer, instruction dispatch and KA42-A lint
```

## VAXstation 3100 Model 30

The [KA42-A board](models/ka42a) uses CVAX microcode assembled with DEC MICRO2. The allocator places 1,590 instructions in a 1,600 × 41-bit control store. The RTL runs the power-up sequence and starts executing the original V1.3 console ROM. Early checks include the halt-code register, diagnostic LEDs, serial line setup and the monochrome cursor command.

Follow the [CVAX build and firmware guide](docs/cvax.md) to prepare the VMS development disk, SIMH executable, microcode inputs and KA42-A ROM. Then run the integration test locally.

```sh
make vaxstation-3100-m30          # Assemble and allocate the control store
make vaxstation-3100-m30-powerup  # Verify the images and trace firmware execution
```

The trace is written to `build/cvax/powerup.log`. The guide describes the current stopping point and distinguishes the RTL run from the separate SIMH reference.

## Machine profiles

Each [profile](profiles) names a machine and selects its CPU, board and devices independently. Machines can share a board. The older names `ka750` and `ka42a` remain aliases for the two profiles above. Inspect either list directly.

```sh
python3 -B tools/machine.py vax-11-750
python3 -B tools/machine.py vaxstation-3100-m30
```

| Directory | Role |
| --- | --- |
| [cpus](cpus) | Processor RTL and CPU-specific microcode tools |
| [devices](devices) | One directory per device or adapter, selectable by multiple models |
| [models](models) | Board wiring, address decoding and machine-specific reference configurations |
| [profiles](profiles) | Machine definitions that select the CPU, board and devices |
| [mister](mister) | MiSTer integration and Quartus staging for the VAX-11/750 |
| [tests](tests) | Simulation testbenches and regression checks |

Both machines share `main`. Start a task branch from current `main` for changes to a CPU, device or board. Add new machines with a profile pointing to an existing or new board directory. Reuse device directories where the hardware matches. The board controls instantiation, addresses, interrupts and DMA.

The source selector includes top-level `.v` files in the selected directories. Use unique filenames because Quartus stages them together. Keep generated images, firmware and local media out of Git.

## VAX-11/750

This project recreates Digital Equipment Corporation’s VAX-11/750 in FPGA logic on the MiSTer DE10-Nano. The KA750 processor executes microinstructions reconstructed from DEC listings. You can operate the machine from its front panel, type commands at the `>>>` console, load a TU58 cartridge and boot VAX/VMS from a virtual disk.

**[Download VAX-11/750 v0.1.0](https://github.com/m0vse/mister-vax/releases/tag/v0.1.0)** for the DE10-Nano. The same FPGA image passed the standalone EVKAA–EVKAE instruction tests on tapes 7 and 8 and [booted VAX/VMS 5.5-2](docs/boot-evidence/df160ed/vms.txt) at Max with 8 MiB and the FP750 installed. EVKAM still needs the online diagnostic supervisor.

Earlier hardware runs completed plain `DI` with 2 MiB and the FP750 installed on the [DPM](docs/diagnostics/def668f-tape1.txt) and [MIC](docs/diagnostics/def668f-tape2.txt) cartridges.

![MiSTer VAX-11/750 front panel above the VAX/VMS V5.5-2 login prompt after UCX startup](docs/vax750-vms.png)

[MiSTer boot evidence](docs/boot-evidence/df160ed/) · [Instruction coverage](#instruction-coverage) · [Open tasks](TODO.md) · [Changelog](CHANGELOG.md)

### What the KA750 core provides

| Hardware | What you can do |
| --- | --- |
| KA750 CPU and optional FP750 | Select 1×, 2×, 3×, 4× or Max speed and configure the floating-point accelerator at reset. |
| Main memory | Select up to 14 MiB of VAX memory backed by the board’s DDR3. |
| Operator panel and console | Use the boot selector, action switch and key, with an 80- or 132-column paper display or a serial terminal over SSH. |
| TU58 and disk controllers | Load console and diagnostic cartridges, attach two MSCP disks, or experiment with RH750 Massbus storage. |
| DEUNA Ethernet | Connect VMS to a LAN using the MiSTer Linux helper with stock MiSTer Main. |

**FTP on VAX/VMS 5.5-2 with UCX V3.3** — If uploads stall, [set the TCP receive quota to 16 KiB and reconnect](docs/deuna-receive.md#ftp-uploads-on-vaxvms). The separate Linux receive fix is in `main` and postdates v0.1.0.

### Getting started

1. Save [downloader_vax.ini](https://github.com/m0vse/mister-vax/releases/latest/download/downloader_vax.ini) beside `downloader.ini` on the SD card and run MiSTer Downloader or Update All. For manual installation see the [release guide](release/). Developers can [build from source](mister/README.md#build-and-test).
2. Put your own cartridges and disks under `/media/fat/games/VAX750/`. The release includes no operating system or diagnostic media. Back up writable disks before testing.
3. Start with the key at **Local** and the action switch at **Halt**. At `>>>`, type `E/G 0` to examine register R0. Follow the [console check](mister/README.md#console-check) to run a short program.
4. To boot an installed system, attach a suitable console cartridge and a bootable system disk as DUA0, then enter `B DUA0`. The [SSH launcher](mister/README.md#remote-launch) can select media and panel settings remotely.

### Testing the KA750

Run the component checks from the repository root. These use synthetic inputs and require no VMS disk or DEC ROMs.

```sh
make test   # Icarus Verilog
make lint   # Verilator
make synth  # Yosys
```

The [hardware diagnostic guide](mister/README.md#current-cpu-diagnostics-over-ssh) covers the original DEC tapes. Record the RBF revision, memory size, FP750 setting and test range with each result. Reaching a monitor prompt verifies the loader. A diagnostic pass requires the test itself to complete.

See the [KA750 engineering notes](docs/KA750.md) for DEC references, instruction coverage, implementation details and regression tests. The [MiSTer guide](mister/README.md) covers display settings, storage, networking and troubleshooting.

### Instruction coverage

The [opcode sweep](tests/opcode_tb.sv) checks **248 of 248 defined single-byte opcodes** for the base KA750 and **2,453 first memory operand encodings**. Aliases count once. The five reserved slots and three escape prefixes are outside that total. The [decimal and exception bench](tests/decimal_tb.sv) separately checks that all 256 FD extensions take the reserved-instruction path without writable control store.

For each opcode, [the execution monitor](tests/native_coverage.sv) requires another instruction dispatch without a reset or external entry. An exception handler can supply that next dispatch. A pass therefore establishes reachability. Individual tests must still check results, flags, memory writes and recovery after a fault.

See the [project to-do list](TODO.md) for remaining hardware and instruction tests.

## Licence

You may redistribute and modify the project's original code, including the RTL, tests and tools, under the [GNU General Public License](LICENSE) as published by the Free Software Foundation, either version 2 or any later version at your option (`GPL-2.0-or-later`). The code comes without warranty.

DEC microcode and firmware, diagnostic and operating system media, and other third-party material remain subject to their own terms. The build preserves the [MiSTer template licence](https://github.com/MiSTer-devel/Template_MiSTer/blob/d6324f239f43d3b357ddcd82326e10533e32af6e/LICENSE).
