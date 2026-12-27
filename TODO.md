# KA750 project tasks

## Hardware verification

- [ ] **DEC C installation.** Run the installer and IVP on the MiSTer with the translation-buffer change in `01c91c4`. Check for repeated stalls at MOVAL and MOVL under varying memory timing.
- [ ] **Diagnostic tapes 1 and 2.** Verify the original monitor and WBUS test on the board, complete the diagnostic control store sequencer and clock controls, then run both full DI sequences. Record skips and the memory and FP750 settings. Keep archived-core results separate.
- [ ] **FP750.** Complete the fraction register controls and verify accelerator detection and arithmetic with the original diagnostics, both installed and absent.

## Hardware fidelity

- [ ] **Reconstruct the ADK translation-buffer replacement circuit.** Trace DC626 REPLACE 0, its clock, preset and both group write enables through the original MIC drawings and DEC EK-GA750-RM-001 scans 33, 36 and 42. Compare the timing with EK-KA750-TD-002 scan 190 (TBGDR). Identify which clock edges occur during stalls, refills and retries before replacing the FPGA pseudorandom timing model. Verify forced selection, hit priority and disabled groups. Run the [MOVAL and MOVL collision tests](tests/tb_collision_tb.sv) with fixed and variable memory delays and repeat the DEC C workload on hardware. Check forward progress as well as the final values.
- [ ] **Time-of-year clock.** Initialise TODR from a valid MiSTer RTC sample on cold load. Preserve guest writes and the unset state when time is unavailable. Test reset, reload and year rollover.
- [ ] **Cold control store.** Verify the reconstructed 0F59 branch against original unpatched ROM evidence and check L0008-YA startup and subsequent PCS loading separately.

## Instruction handling gaps

The [CPU engine](rtl/ka750/ka750_engine.v) currently reports some cases as unsupported. These need architectural handling.

- [ ] **Processor registers.** Complete MFPR/MTPR privilege and reserved-operand faults, including ASTLVL 5–7 and invalid page-register writes. Check that rejected writes preserve state. Audit remaining IPR and TXDB functions against the KA750 register map.
- [ ] **Bit branches.** Deliver the reserved-operand fault for out-of-range register bit positions. Check that the base register and condition codes remain intact.
- [ ] **Interlocks.** Implement contention between lock masters and the 64 µs timeout. Verify cross-page write unlock and recovery. The [queue tests](tests/interlock_tb.sv) already check rollback and header unlock with a single requester.

## Instruction verification

These are gaps in test evidence. Some paths may already work. Close each item with a regression and fix any discrepancies it exposes.

- [ ] **Integer traps.** Enable integer overflow trapping (IV) for arithmetic, shifts and conversions, including CVTPL and floating-to-integer conversions. Follow DIV and EDIV divide-by-zero through the handler. Check writeback, trap code, saved PC and PSL in the [arithmetic bench](tests/arithmetic_tb.sv).
- [ ] **Packed decimal.** Exercise multi-digit DIVP quotients and mapped probes, EDITPC patterns beyond one digit and END, and MOVP lengths beyond three digits. Check decimal overflow trapping (DV), MOVP fault restart and CVTPL recovery through the page-fault handler.
- [ ] **Floating point.** Exercise D-floating exponent overflow and underflow on add, subtract, multiply and divide. Check fault restart and additional memory destinations with the accelerator enabled and disabled.
- [ ] **Addressing.** Extend the [destination tests](docs/KA750.md#instruction-coverage-snapshot) beyond the sampled combinations. Check PC destinations and illegal forms, mapped PUSHR faults and word-sized memory masks, including register rollback.
- [ ] **Virtual memory.** Add successful P1 stores, invalid-page PROBER/PROBEW restart, speculative fetch faults and full recovery of split MOVQ writes. Verify both pages and check for duplicate writes in the [mapping bench](tests/mapping_tb.sv).
- [ ] **Strings.** Add backward overlapping MOVC3/MOVC5 fault restart and interrupt-driven restart of move and compare loops. The [string bench](tests/string_tb.sv) already covers forward byte and longword fault recovery, CMPC3/5 and MOVTC/MOVTUC restart.
- [ ] **Privilege transitions and interrupts.** Exercise CHMx stack-probe failures and interrupt-stack halts, AST and PME effects, and competing device interrupts during restartable instructions. Verify stack selection and REI resumption.
