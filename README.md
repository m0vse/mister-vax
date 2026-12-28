# VAX for MiSTer

The **VAX-11/750** is the working FPGA target. The **[VAXstation 3100 Model 30](docs/cvax.md)** is in development. Its CVAX RTL runs early console firmware in simulation. It has no FPGA image yet.

## Machine profiles

Each file in [profiles](profiles) selects a CPU family, board and implemented devices. The KA750 remains the default for the existing Make targets. Run `python3 tools/machine.py ka750` to see the exact Verilog source list shared by whole-machine simulation, synthesis and board staging.

| Folder | Contents |
| --- | --- |
| [cpus](cpus) | KA750 and CVAX processor RTL and CVAX assembly tools |
| [devices](devices) | One directory per device or adapter, including the TU58, 8251 and DEUNA |
| [models](models) | Board integration and machine-specific reference configurations |
| [mister](mister) | MiSTer platform integration for the 750 |

Each selected folder contributes its top-level `.v` files. Keep testbenches outside those source folders and use unique filenames because Quartus stages the selected sources in one directory. Device selection controls compilation. The board owns instantiation, addresses, interrupts and DMA wiring. The KA750 interfaces retain their existing names and timing.

## VAX-11/750

This project recreates Digital Equipment Corporation’s VAX-11/750 in FPGA logic on the MiSTer DE10-Nano. The KA750 processor executes microinstructions reconstructed from DEC listings. You can operate the machine from its front panel, type commands at the `>>>` console, load a TU58 cartridge and boot VAX/VMS from a virtual disk.

**VAX/VMS 5.5-2 has booted on physical MiSTer hardware.** DEC TCP/IP Services (UCX) has also exchanged traffic on the LAN. The independent KA750 completed plain `DI` on both original TU58 cartridges with 2 MiB and the FP750 installed. See the serial captures for [DPM](docs/diagnostics/def668f-tape1.txt) and [MIC](docs/diagnostics/def668f-tape2.txt). The core is under development. CPU diagnostics, maintenance controls and workloads such as the DEC C installation still need testing and fixes.

![MiSTer VAX-11/750 front panel above the VAX/VMS V5.5-2 login prompt after UCX startup](docs/vax750-vms.png)

[MiSTer boot evidence](docs/boot-evidence/bf69d24/) · [Instruction coverage](#instruction-coverage) · [Open tasks](TODO.md) · [Changelog](CHANGELOG.md)

## What the core provides

| Hardware | What you can do |
| --- | --- |
| KA750 CPU and optional FP750 | Select 1×, 2×, 3×, 4× or Max speed and configure the floating-point accelerator at reset. |
| Main memory | Select up to 14 MiB of VAX memory backed by the board’s DDR3. |
| Operator panel and console | Use the boot selector, action switch and key, with an 80- or 132-column paper display or a serial terminal over SSH. |
| TU58 and disk controllers | Load console and diagnostic cartridges, attach two MSCP disks, or experiment with RH750 Massbus storage. |
| DEUNA Ethernet | Connect VMS to a LAN using the MiSTer Linux helper with stock MiSTer Main. |

## Getting started

1. Follow the [MiSTer build guide](mister/README.md#build-and-test) for Quartus, the pinned MiSTer template and locally supplied firmware.
2. Place the built VAX750 RBF in `/media/fat/_Computer/` and your media in `/media/fat/games/VAX750/`. Keep a backup of writable system disks.
3. Start with the key at **Local** and the action switch at **Halt**. At `>>>`, type `E/G 0` to examine register R0. Follow the [console check](mister/README.md#console-check) to run a short program.
4. To boot an installed system, attach a suitable console cartridge and a bootable system disk as DUA0, then enter `B DUA0`. The [SSH launcher](mister/README.md#remote-launch) can select media and panel settings remotely.

## Testing the KA750

Run the component checks from the repository root. These use synthetic inputs and require no VMS disk or DEC ROMs.

```sh
make test   # Icarus Verilog
make lint   # Verilator
make synth  # Yosys
```

The [hardware diagnostic guide](mister/README.md#current-cpu-diagnostics-over-ssh) covers the original DEC tapes. Record the RBF revision, memory size, FP750 setting and test range with each result. Reaching a monitor prompt verifies the loader. A diagnostic pass requires the test itself to complete.

See the [KA750 engineering notes](docs/KA750.md) for DEC references, instruction coverage, implementation details and regression tests. The [MiSTer guide](mister/README.md) covers display settings, storage, networking and troubleshooting.

## Instruction coverage

The [opcode sweep](tests/opcode_tb.sv) checks **248 of 248 defined single-byte opcodes** for the base KA750 and **2,453 first memory operand encodings**. Aliases count once. The five reserved slots and three escape prefixes are outside that total. The [decimal and exception bench](tests/decimal_tb.sv) separately checks that all 256 FD extensions take the reserved-instruction path without writable control store.

For each opcode, [the execution monitor](tests/native_coverage.sv) requires another instruction dispatch without a reset or external entry. An exception handler can supply that next dispatch. A pass therefore establishes reachability. Individual tests must still check results, flags, memory writes and recovery after a fault.

See the [project to-do list](TODO.md) for remaining hardware and instruction tests.

## Licence

You may redistribute and modify the project's original code, including the RTL, tests and tools, under the [GNU General Public License](LICENSE) as published by the Free Software Foundation, either version 2 or any later version at your option (`GPL-2.0-or-later`). The code comes without warranty.

DEC microcode and firmware, diagnostic and operating system media, and other third-party material remain subject to their own terms. The build preserves the [MiSTer template licence](https://github.com/MiSTer-devel/Template_MiSTer/blob/d6324f239f43d3b357ddcd82326e10533e32af6e/LICENSE).
