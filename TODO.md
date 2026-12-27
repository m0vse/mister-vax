# KA750 project tasks

## Hardware verification

- [ ] **Investigate DEUNA under sustained FTP traffic.** During an active-mode ASCII upload from RetroNAS to UCX 3.3, the client timed out waiting for the final FTP reply for `BROWSE.C` (36,816 bytes). The VAX still answered ping. The transfer succeeded after changing pacing, timeout and retry behaviour together. Reproduce with the original 30-second timeout, then vary pacing and timeout independently. Compare the FTP replies and TCP retransmissions with DEUNA ring progress, interrupt delivery, LAN helper drops and UCX logs. Verify file contents after each run and add a regression if the fault is isolated to RTL.
- [x] **DEC C installation verification.** On MiSTer build `b95dcff`, `@SYS$TEST:DECC$IVP.COM` passed after running `@SYS$STARTUP:CCXX$STARTUP.COM`.
- [x] **CPU stress test.** Both DEC C builds of [CPUTEST](tests/CPUTEST/CPUTEST.C) passed all ten rounds on the MiSTer with `/NOOPTIMIZE` and `/OPTIMIZE`. The [build procedure](tests/CPUTEST/BUILD.COM) runs both variants.
- [ ] **Translation-buffer retries.** Check for repeated MOVAL and MOVL stalls under varying memory timing after `01c91c4`.
- [x] **4× retest.** VUPS and both CPUTEST builds (`/OPTIMIZE` and `/NOOPTIMIZE`) completed successfully at 4× on the MiSTer after the translation-buffer change. On `b7aac94` with FP750 both disabled and enabled, the 1×, 2×, 3×, 4× and Max runs measured 0.6, 1.2, 1.8, 2.6 and 3.4 VUPS. Both earlier 4× runs stalled. With FP750 disabled, the CPU recovered after a stall at PC 8044828E. With it enabled, switching to Max restored progress.
- [x] **Tape 1 through 2D.** Original firmware simulation passed 01–2D. On MiSTer build `503bf70` with BE-S029O-DE, Max, 14 MB and FP750 enabled, Ctrl-D from Halt, `TE/C` and plain `DI` passed 01–2D. Test 2E stopped in subtest 02 with data 2, 3, 0B. The previous image stopped at 2C.
- [ ] **DPM group survey.** Each range below started separately on that board. Entries after a stop in the same range remain unverified. The monitor detected the FPA and Boot C but reported microcode revision 00. Check the revision readback.

  | Range | First stop | Error | Reported logic |
  | --- | --- | --- | --- |
  | Plain DI | 2E | 0175 | ALK |
  | 2F–35 | 31 | 0229 | ALK |
  | 32–50 | Passed | — | — |
  | 51–68 | 66 | 0045 | SAC |
  | 67–70 | 68 | 0132 | CCS |
  | 69–70 | 6B | 00B3 | ADD, PRK, MIC |
  | 71–7A | 77 | 007E | 1803 vs 1802 |
  | 78–8E | 7A | 0069 | INT, UTR, UBI, MIC |
  | 8F–98 | 8F | 0078 | CCC |
  | 99–AA | 9A | 0068 | CCC |
  | AB–CE | B7 | 0053 | PHB |
  | CF–DD | D0 | 005F | IRD, PHB |
  | DE–E8 | DF | 0068 | SAC, DPM, FPA |

- [ ] **Resolve ECKAB 068 with PCS installed.** Compare another DEC revision with BE-S029O-DE before changing DCS timing. ECKAB V09.01 scans 510–512 lines 1140–1142 specify LOADDCS count 11 hex and FETCH 0C. The read routine at tape offset 1134A hex contains 18 orders (00–11), including two rows labelled 0A in the listing. The first loop-back occupies index 0C and the second is at 11. The firmware trace shows F801 returning from pointer 11 after loading 00–10. FETCH 0C loops back before VA is initialized and READ.PHY sees F0C000, causing machine check 0028. Suppressing just the first clear ran past the loaded range and failed 015D. Verify the original byte stream and counter semantics independently. Do not skip the test or hide the installed PCS.
- [ ] **Diagnostic tapes 1 and 2.** Run both full DI sequences on the current KA750. Expand VBUS probe coverage and verify trap and parity handling beyond the initial DPM tests. Record skips and the memory and FP750 settings. Keep archived-core results separate.
- [ ] **FP750.** Complete the fraction register controls and verify accelerator detection and arithmetic with the original diagnostics, both installed and absent.

## Diagnostic coverage on the current KA750

The hardware table above describes the installed RBF. Earlier reference CPU passes establish the expected behaviour of the cartridges. Only a fresh run on this KA750 verifies the implementation.

- [x] Original firmware simulation completed tape 1 `DI TE:01 35` in one command after the ALK changes. Keep the combined prefix as the default private firmware regression.
- [ ] Verify both cartridges with `make rdm-test RDM_BOARD=/path/to/prepared-board ECKAA_TAPE=/path/to/cartridge.TAP FULL_DI=1`, once per tape. The monitor must emit every marker through E8 or 92, report END OF PASS 01 and return to MIC>. Repeat on the MiSTer with the FP750 enabled. Record any optional hardware exclusions.
- [ ] **Bus and trap paths.** Audit MP01024 MIC04 E44/E84, UBI15 E16 and DPM21 against the 40 VBUS bits. Check the RDCTRL halt enables, CSTRP retention and explicit strobe priority against ECKAA pp.41 and 197. Recheck DPM 66, 68, C2–CD and MIC 1F, 22 and 7A together. MIC 1F and 22 still miss the 0028 trap after the parity decoder change.
- [ ] **Address and cache paths.** Tape 2 has passed 01–11 across separate simulations. Trace 12 against DC626 and DC624. The diagnostic cache mode passed 15–1A. Check parity injection, tag validity and the fault response together before repeating the longer march tests.
- [ ] **Dispatch and status.** Recheck the DC629 counter and status outputs, DC610 branches and DC621 instruction dispatch. Separate monitor runs passed B6–BF and 73–79, then stopped at C0 and 7A respectively.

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
