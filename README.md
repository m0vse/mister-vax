# VAX for MiSTer

This repository builds DEC VAX machines from processor, board and device models. Each machine has a profile and its own hardware integration. **VAX-11/750 is the default MiSTer target.** The [experimental VAXstation core](docs/ka42-disk.md) supports serial and monochrome consoles plus a separate GPX colour build on MiSTer.

| Machine | Profile | Processor | What runs today |
| --- | --- | --- | --- |
| [VAX-11/750](#vax-11750) | [vax-11-750](profiles/vax-11-750.json) | [KA750](cpus/ka750) with optional FP750 | [MiSTer FPGA core](mister/README.md) with console, storage, Ethernet and verified VAX/VMS boot |
| [VAXstation 3100 Model 30](#vaxstation-3100-model-30) | [vaxstation-3100-m30](profiles/vaxstation-3100-m30.json) | [CVAX](cpus/cvax) | NetBSD/vax 9.5 and VAX/VMS 5.5-2 from writable SCSI on MiSTer. OpenVMS 7.3 with monochrome or GPX DECwindows and separate serial login |

[VAX-11/750 installation and quick start](docs/quick-start.md) · [Download boot media](docs/quick-start.md#download-the-media)

## Choose a model

For a physical system, start with [VAX-11/750 setup](#getting-started). For development, run these checks from the repository root with Python 3, Icarus Verilog and Verilator. They use synthetic inputs and need no DEC media.

```sh
make test lint        # VAX-11/750 and shared checks
make cvax-seq-test    # CVAX sequencer, instruction dispatch and KA42-A lint
```

## VAXstation 3100 Model 30

The [KA42-A board](models/ka42a) boots NetBSD/vax 9.5 from DKA0 and
[VAX/VMS 5.5-2 from DKA100](docs/ka42-disk.md) to multi-user operation on
[MiSTer](docs/ka42-disk.md#mister-timing). These boots use the serial console.
Boot NetBSD with `B DKA0` or VMS with `B DKA100` for these disk assignments.
[SCSI-B](docs/ka42-disk.md#scsi-b-and-test-6) accepts a separate DKB0 disk
in slot 3. TEST 6 passes on MiSTer with DKB0 mounted. The [integrated Main adapter](docs/ka42-disk.md#lan-ethernet-through-main)
offers wired LAN access without a separate service. NetBSD has been
tested on isolated Ethernet. OpenVMS V7.3 with 32 MiB reaches the
monochrome DECwindows Motif 1.2-6 login window, and TCP/IP Services
V5.3 acquired a wired LAN lease via DHCP. [MONO TEST F](docs/ka42-disk.md#mono-and-test-f)
passes on MiSTer and the V1.3 firmware automatically boots DKA100 with
the saved boot settings.

[F12 → Console](docs/ka42-disk.md#f12-console-selection) defaults to
Serial Console. [Monochrome](docs/ka42-disk.md#monochrome) selects
the 1024 × 864 framebuffer, LK201 keyboard and VSXXX mouse at reset.
[VMS 5.5-2](docs/ka42-disk.md#vms-on-the-workstation) boots from DKA100
to a DECwindows desktop with a simultaneous serial login on TTA3.
The F12 [memory setting](docs/ka42-disk.md#installed-memory) selects
4, 8, 12, 16 (default), 20, 24 or 32 MiB after reset.
After expanding RAM on VMS, check `SHOW MEMORY/PHYSICAL`. AUTOGEN
may need to recalculate `PHYSICALPAGES` before VMS uses the extra memory.
[GPX](docs/cvax.md#planned-color-graphics-options) passes the 8PLN ROM’s
TEST 4 on MiSTer. The [experimental GPX build](docs/cvax.md#experimental-gpx-build)
uses a separate RBF and ROM. VMS 5.5-2 boots to a serial login with GPX.
On MiSTer, DKA100 automatically boots to the colour DECwindows login window.
OpenVMS 7.3 also boots to GPX with 32 MiB. A desktop login, a FileView
move and the Views menu worked alongside TTA3 and wired DHCP. The strip
of text seen below FileView on an older build did not recur in this check.
The [SPX option](docs/cvax.md#spx-accelerator) runs the firmware and
OpenVMS 7.3 text console at 1280 × 1024 on MiSTer. SPX remains experimental.
On VAX/VMS 5.5-2 the [SPX colour login](docs/spx-decwindows.md)
works. FileView displayed filenames and window decorations, moved in
both directions and opened Views under the pointer. The SPX desktop
still needs testing on OpenVMS 7.3.
In the standard build, GPX Colour and SPX Colour still use serial.

DEC MICRO2 and the control-store allocator place 1,590 CVAX microinstructions
in a 1,600 × 41-bit store. Tests cover the original V1.3 firmware, memory
management, floating point, interrupts and the 1 KiB primary cache.
The original V1.3 interval timer diagnostic passed at power-up and in
13 consecutive console runs on MiSTer. The corrected build still scores
3.56 VUPS+ under VMS in serial mode. With DECwindows open, GPX measured 2.62–2.63 before
DDR interleaving and 3.32 after it, with FileView stalled during the latter run. The [TEST 8 investigation](docs/ka42-disk.md#interval-timer-and-instruction-fetch)
explains how instruction fetch timing affects diagnostics and reports
[VUPS+](bench/VUPS_PLUS.COM) results for the different builds.

The serial console uses DZ line 3. The V1.3 ROM skips that line during
[TEST C](docs/ka42-disk.md#dz-serial-diagnostic), so `? C 0080 0000.4001`
is expected. All four lines passed on MiSTer with the diskless local-console build.

The [MiSTer launcher](mister/ka42/VAXstation.mgl) supports [unattended DKA0 startup](docs/ka42-disk.md#persistent-settings-and-unattended-boot), persistent watch RAM and selectable clock conventions for different guests.

Follow the [CVAX build and firmware guide](docs/cvax.md) to prepare the VMS development disk, SIMH executable, microcode inputs and KA42-A ROM. Then run the integration test locally.

```sh
make vaxstation-3100-m30          # Assemble and allocate the control store
make cvax-cpu-test                # CPU, floating-point and exception tests against the microcode
make vaxstation-3100-m30-powerup  # Verify the images and trace firmware execution
make vaxstation-3100-m30-mmu-test # Check the ROM through an MMU diagnostic milestone
make vaxstation-3100-m30-fp-test  # Exercise firmware floating-point operations
make vaxstation-3100-m30-lan-test # Check through LANCE register setup
make vaxstation-3100-m30-menu-test # Check the title and language menu, save console.bmp
make vaxstation-3100-m30-console-test # Select English and check the >>> prompt
python3 -B tools/check_ka42a.py --fetch --rzrz
python3 -B tools/check_ka42a.py --fetch --bootfs
make vaxstation-3100-m30-loader-test # Check the NetBSD loader banner and clock
make vaxstation-3100-m30-kernel-test # Check early kernel execution
make vaxstation-3100-m30-serial-test # Verify NetBSD probes both SCSI buses
make vaxstation-3100-m30-installer-test # Boot to sysinst and accept English
```

The menu test saves the monochrome firmware display in `build/cvax/console.bmp`.
The installer test starts from reset, boots DKA0, checks user-mode execution
after NetBSD mounts md0a and presses Enter at the language prompt. It saves
the DZ line 3 transcript in `build/cvax/installer-console.txt`. The installer
runs from a RAM disk. The installer image is read-only. See the [hard disk and MiSTer guide](docs/ka42-disk.md) for writable DKA0 and the serial-console core.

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

**[Download VAX-11/750 v0.1.1](https://github.com/m0vse/mister-vax/releases/tag/v0.1.1)** for the DE10-Nano. The same FPGA image passed the standalone EVKAA–EVKAE instruction tests on tapes 7 and 8 and [booted VAX/VMS 5.5-2](docs/boot-evidence/df160ed/vms.txt) at Max with 8 MiB and the FP750 installed. EVKAM still needs the online diagnostic supervisor.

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

**FTP on VAX/VMS 5.5-2 with UCX V3.3** — If uploads stall, [set the TCP receive quota to 16 KiB and reconnect](docs/deuna-receive.md#ftp-uploads-on-vaxvms). Version 0.1.1 includes the Linux Ethernet receive fix.

### Getting started

**[Installation and quick start](docs/quick-start.md)** covers the MiSTer core, TU58 and OS downloads, F12 mounts, VMS installation and diagnostics. Developers can [build from source](mister/README.md#build-and-test).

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
