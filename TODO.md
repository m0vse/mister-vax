# KA750 project tasks

This list tracks current work on the self-built KA750. The [engineering notes](docs/KA750.md) also contain historical progress reports.

## Hardware verification

- [ ] **DEC C installation.** Run the installer and IVP on the MiSTer with the translation-buffer change in `01c91c4`. Check for repeated stalls at MOVAL and MOVL under varying memory timing.
- [ ] **Diagnostic tapes 1 and 2.** Verify the original monitor and WBUS test on the board, complete the diagnostic control store sequencer and clock controls, then run both full DI sequences. Record skips and the memory and FP750 settings. Keep archived-core results separate.
- [ ] **FP750.** Complete the fraction register controls and verify accelerator detection and arithmetic with the original diagnostics, both installed and absent.

## Hardware fidelity

- [ ] **Reconstruct the ADK translation-buffer replacement circuit.** Trace DC626 REPLACE 0, its clock, preset and both group write enables through the original MIC drawings and DEC EK-GA750-RM-001 scans 33, 36 and 42. Compare the timing with EK-KA750-TD-002 scan 190 (TBGDR). Identify which clock edges occur during stalls, refills and retries before replacing the FPGA pseudorandom timing model. Verify forced selection, hit priority and disabled groups. Run the [MOVAL and MOVL collision tests](tests/tb_collision_tb.sv) with fixed and variable memory delays and repeat the DEC C workload on hardware. Check forward progress as well as the final values.
- [ ] **Time-of-year clock.** Initialise TODR from a valid MiSTer RTC sample on cold load. Preserve guest writes and the unset state when time is unavailable. Test reset, reload and year rollover.
- [ ] **Cold control store.** Verify the reconstructed 0F59 branch against original unpatched ROM evidence and check L0008-YA startup and subsequent PCS loading separately.
