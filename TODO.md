# KA750 project tasks

## Hardware verification

- [ ] **Investigate DEUNA under sustained FTP traffic.** During an active-mode ASCII upload from RetroNAS to UCX 3.3, the client timed out waiting for the final FTP reply for `BROWSE.C` (36,816 bytes). The VAX still answered ping. The transfer succeeded after changing pacing, timeout and retry behaviour together. Reproduce with the original 30-second timeout, then vary pacing and timeout independently. Compare the FTP replies and TCP retransmissions with DEUNA ring progress, interrupt delivery, LAN helper drops and UCX logs. Verify file contents after each run and add a regression if the fault is isolated to RTL.
- [x] **DEC C installation verification.** On MiSTer build `b95dcff`, `@SYS$TEST:DECC$IVP.COM` passed after running `@SYS$STARTUP:CCXX$STARTUP.COM`.
- [x] **CPU stress test.** Both DEC C builds of [CPUTEST](tests/CPUTEST/CPUTEST.C) passed all ten rounds on the MiSTer with `/NOOPTIMIZE` and `/OPTIMIZE`. The [build procedure](tests/CPUTEST/BUILD.COM) runs both variants.
- [ ] **Translation-buffer retries.** Check for repeated MOVAL and MOVL stalls under varying memory timing after `01c91c4`.
- [x] **4× retest.** VUPS and both CPUTEST builds (`/OPTIMIZE` and `/NOOPTIMIZE`) completed successfully at 4× on the MiSTer after the translation-buffer change. On `b7aac94` with FP750 both disabled and enabled, the 1×, 2×, 3×, 4× and Max runs measured 0.6, 1.2, 1.8, 2.6 and 3.4 VUPS. Both earlier 4× runs stalled. With FP750 disabled, the CPU recovered after a stall at PC 8044828E. With it enabled, switching to Max restored progress.
- [x] **Tape 1 in simulation.** The original monitor completed `DI TE:1 14` on the current KA750 in one run.
- [ ] **DPM group survey.** On the combined KA750 simulation, 51–5E and 71–72 completed. 2C and 31 advanced to subtest 02. Investigate ALUS0 retention, divide sequencing, 36, SRK 5F, prefetch 6B and DC610 (8F varies with preceding state, 91 and 9A also stopped in separate runs). Recheck B6, D0 and DF with FP750 enabled. Confirm backup stack wrap and condition-code equations independently. Run the uninterrupted prefix through 2B and repeat with `DPM_SURVEY=1`. A stop leaves the rest of that range unverified.
- [ ] **Diagnostic tapes 1 and 2.** Run both full DI sequences on the current KA750. Expand VBUS probe coverage and verify trap and parity handling beyond the initial DPM tests. Record skips and the memory and FP750 settings. Keep archived-core results separate.
- [ ] **FP750.** Complete the fraction register controls and verify accelerator detection and arithmetic with the original diagnostics, both installed and absent.

## Hardware fidelity

- [ ] **Reconstruct the ADK translation-buffer replacement circuit.** Trace DC626 REPLACE 0, its clock, preset and both group write enables through the original MIC drawings and DEC EK-GA750-RM-001 scans 33, 36 and 42. Compare the timing with EK-KA750-TD-002 scan 190 (TBGDR). Identify which clock edges occur during stalls, refills and retries before replacing the FPGA pseudorandom timing model. Verify forced selection, hit priority and disabled groups. Run the [MOVAL and MOVL collision tests](tests/tb_collision_tb.sv) with fixed and variable memory delays and repeat the DEC C workload on hardware. Check forward progress as well as the final values.
- [x] **Time-of-year clock RTL.** Seed the UBI scratchpad from MiSTer local time on cold load. Simulate invalid input, guest writes, reset, reload and year boundaries.
- [x] **MiSTer TODR readback.** On `6361e21` an MFPR program returned `C9B00E57` and `C9B00F40` about 2.3 seconds apart on 27 December 2026.
- [x] **Simulated VMS cold boot.** Installed VMS 5.5-2 reached `Username:` without a date prompt and OPCOM reported 27-DEC-2026.
- [ ] **Clock on hardware.** Compare MiSTer `date` and VMS `SHOW TIME` after a cold load, confirm installed VMS boots without a date prompt, and repeat across New Year with a previously used disk.
- [ ] **Cold control store.** Verify the reconstructed 0F59 branch against original unpatched ROM evidence and check L0008-YA startup and subsequent PCS loading separately.

## Instruction handling

The [fault and interlock regression](tests/instruction_fault_tb.sv) runs in CI.
See the [engineering notes](docs/KA750.md#instruction-faults-and-cmi-locks) for scope.

- [x] Route nonkernel MFPR/MTPR and invalid processor register accesses to the DEC fault entries. Check ASTLVL, page-register writes, TXDB and diagnostic register access.
- [x] Check the reserved operand entry, unchanged register and condition codes for E0–E7 register positions −1 and 32.
- [x] Exercise a competing CMI lock requester, the 64 µs timeout, split unlock and second-page denial in simulation.
- [ ] Trace exception delivery through SCB entry and restart for these fault cases. Check lock recovery after a denied page with a second master connected. The MiSTer currently has one lock requester.

## Instruction verification

These are gaps in test evidence. Some paths may already work. Close each item with a regression and fix any discrepancies it exposes.

- [ ] **Integer traps.** Enable integer overflow trapping (IV) for arithmetic, shifts and conversions, including CVTPL and floating-to-integer conversions. Follow DIV and EDIV divide-by-zero through the handler. Check writeback, trap code, saved PC and PSL in the [arithmetic bench](tests/arithmetic_tb.sv).
- [ ] **Packed decimal.** Exercise multi-digit DIVP quotients and mapped probes, EDITPC patterns beyond one digit and END, and MOVP lengths beyond three digits. Check decimal overflow trapping (DV), MOVP fault restart and CVTPL recovery through the page-fault handler.
- [ ] **Floating point.** Exercise D-floating exponent overflow and underflow on add, subtract, multiply and divide. Check fault restart and additional memory destinations with the accelerator enabled and disabled.
- [ ] **Addressing.** Extend the [destination tests](docs/KA750.md#instruction-coverage-snapshot) beyond the sampled combinations. Check PC destinations and illegal forms, mapped PUSHR faults and word-sized memory masks, including register rollback.
- [ ] **Virtual memory.** Add successful P1 stores, invalid-page PROBER/PROBEW restart, speculative fetch faults and full recovery of split MOVQ writes. Verify both pages and check for duplicate writes in the [mapping bench](tests/mapping_tb.sv).
- [ ] **Strings.** Add backward overlapping MOVC3/MOVC5 fault restart and interrupt-driven restart of move and compare loops. The [string bench](tests/string_tb.sv) already covers forward byte and longword fault recovery, CMPC3/5 and MOVTC/MOVTUC restart.
- [ ] **Privilege transitions and interrupts.** Exercise CHMx stack-probe failures and interrupt-stack halts, AST and PME effects, and competing device interrupts during restartable instructions. Verify stack selection and REI resumption.
