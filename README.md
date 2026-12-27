# VAX-11/750 for MiSTer

This project recreates Digital Equipment Corporation’s VAX-11/750 in FPGA logic on the MiSTer DE10-Nano. The KA750 processor executes microinstructions reconstructed from DEC listings. You can operate the machine from its front panel, type commands at the `>>>` console, load a TU58 cartridge and boot VAX/VMS from a virtual disk.

**VAX/VMS 5.5-2 has booted on physical MiSTer hardware.** DEC TCP/IP Services (UCX) has also exchanged traffic on the LAN. The core is under development. CPU diagnostics, maintenance controls and workloads such as the DEC C installation still need testing and fixes.

![MiSTer VAX-11/750 front panel above the VAX/VMS V5.5-2 login prompt after UCX startup](docs/vax750-vms.png)

[Instruction coverage](#instruction-coverage) · [Full to-do list](#project-to-do-list)

## What the core provides

| Hardware | What you can do |
| --- | --- |
| KA750 CPU and optional FP750 | Select 1×, 2×, 3×, 4× or Max speed and configure the floating-point accelerator at reset. |
| Main memory | Select up to 14 MiB of VAX memory backed by the board’s DDR3. |
| Operator panel and console | Use the boot selector, action switch and key, with an 80- or 132-column paper display or a serial terminal over SSH. |
| TU58 and disk controllers | Load console and diagnostic cartridges, attach two MSCP disks, or experiment with RH750 Massbus storage. |
| DEUNA Ethernet | Connect VMS to a LAN using the MiSTer Linux helper with stock MiSTer Main. |

## Getting started

1. Follow the [MiSTer build guide](mister/README.md#build-and-test) for Quartus, the pinned MiSTer template and locally supplied firmware. See the [microcode notes](firmware/cmt098/NOTICE.md) for provenance.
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

## Project to-do list

### Hardware verification

- [ ] **DEC C installation.** Run the installer and IVP on the MiSTer with the translation-buffer change in `01c91c4`. Check for repeated stalls at MOVAL and MOVL under varying memory timing.
- [ ] **Diagnostic tapes 1 and 2.** Verify the original monitor and WBUS test on the board, complete the diagnostic control store sequencer and clock controls, then run both full DI sequences. Record skips and the memory and FP750 settings. Keep archived-core results separate.
- [ ] **FP750.** Complete the fraction register controls and verify accelerator detection and arithmetic with the original diagnostics, both installed and absent.

### Hardware fidelity

- [ ] **Reconstruct the ADK translation-buffer replacement circuit.** Trace DC626 REPLACE 0, its clock, preset and both group write enables through the original MIC drawings and DEC EK-GA750-RM-001 scans 33, 36 and 42. Compare the timing with EK-KA750-TD-002 scan 190 (TBGDR). Identify which clock edges occur during stalls, refills and retries before replacing the FPGA pseudorandom timing model. Verify forced selection, hit priority and disabled groups. Run the [MOVAL and MOVL collision tests](tests/tb_collision_tb.sv) with fixed and variable memory delays and repeat the DEC C workload on hardware. Check forward progress as well as the final values.
- [ ] **Time-of-year clock.** Initialise TODR from a valid MiSTer RTC sample on cold load. Preserve guest writes and the unset state when time is unavailable. Test reset, reload and year rollover.
- [ ] **Cold control store.** Verify the reconstructed 0F59 branch against original unpatched ROM evidence and check L0008-YA startup and subsequent PCS loading separately.

### Instruction handling gaps

The [CPU engine](rtl/ka750/ka750_engine.v) currently reports some cases as unsupported. These need architectural handling.

- [ ] **Processor registers.** Complete MFPR/MTPR privilege and reserved-operand faults, including ASTLVL 5–7 and invalid page-register writes. Check that rejected writes preserve state. Audit remaining IPR and TXDB functions against the KA750 register map.
- [ ] **Bit branches.** Deliver the reserved-operand fault for out-of-range register bit positions. Check that the base register and condition codes remain intact.
- [ ] **Interlocks.** Implement contention between lock masters and the 64 µs timeout. Verify cross-page write unlock and recovery. The [queue tests](tests/interlock_tb.sv) already check rollback and header unlock with a single requester.

### Instruction verification

These are gaps in test evidence. Some paths may already work. Close each item with a regression and fix any discrepancies it exposes.

- [ ] **Integer traps.** Enable integer overflow trapping (IV) for arithmetic, shifts and conversions, including CVTPL and floating-to-integer conversions. Follow DIV and EDIV divide-by-zero through the handler. Check writeback, trap code, saved PC and PSL in the [arithmetic bench](tests/arithmetic_tb.sv).
- [ ] **Packed decimal.** Exercise multi-digit DIVP quotients and mapped probes, EDITPC patterns beyond one digit and END, and MOVP lengths beyond three digits. Check decimal overflow trapping (DV), MOVP fault restart and CVTPL recovery through the page-fault handler.
- [ ] **Floating point.** Exercise D-floating exponent overflow and underflow on add, subtract, multiply and divide. Check fault restart and additional memory destinations with the accelerator enabled and disabled.
- [ ] **Addressing.** Extend the [destination tests](docs/KA750.md#instruction-coverage-snapshot) beyond the sampled combinations. Check PC destinations and illegal forms, mapped PUSHR faults and word-sized memory masks, including register rollback.
- [ ] **Virtual memory.** Add successful P1 stores, invalid-page PROBER/PROBEW restart, speculative fetch faults and full recovery of split MOVQ writes. Verify both pages and check for duplicate writes in the [mapping bench](tests/mapping_tb.sv).
- [ ] **Strings.** Add backward overlapping MOVC3/MOVC5 fault restart and interrupt-driven restart of move and compare loops. The [string bench](tests/string_tb.sv) already covers forward byte and longword fault recovery, CMPC3/5 and MOVTC/MOVTUC restart.
- [ ] **Privilege transitions and interrupts.** Exercise CHMx stack-probe failures and interrupt-stack halts, AST and PME effects, and competing device interrupts during restartable instructions. Verify stack selection and REI resumption.
