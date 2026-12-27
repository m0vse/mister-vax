# KA750 changelog

Completed changes and verification milestones. See [TODO](TODO.md) for open work.

## Unreleased

### Diagnostic simulation

- Original firmware simulation completed tape 1 `DI TE:01 35` in one command after the ALK changes. This is the default tape 1 firmware regression.
- The original MIC monitor completed tape 2 ranges `25–2C`, `2D–34` and `35–40` as separate commands. These runs covered translation-buffer readback, replacement and trap signalling.
- The MOVL and MOVAL translation-buffer collision regression passed 73 fixed and variable memory timing cases.

### MiSTer diagnostic baseline

- **Tape 1 through 2D.** Original firmware simulation passed 01–2D. On MiSTer build `503bf70` with BE-S029O-DE, Max, 14 MB and FP750 enabled, Ctrl-D from Halt, `TE/C` and plain `DI` passed 01–2D. Test 2E stopped in subtest 02 with data 2, 3, 0B. The previous image stopped at 2C.

Each additional range started separately on `503bf70`. A stop leaves later tests in that range unverified. The monitor detected the FPA and Boot C and reported microcode revision 00.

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

### DEC C and performance on MiSTer

- **DEC C installation verification.** On MiSTer build `b95dcff`, `@SYS$TEST:DECC$IVP.COM` passed after running `@SYS$STARTUP:CCXX$STARTUP.COM`.
- **CPU stress test.** Both DEC C builds of [CPUTEST](tests/CPUTEST/CPUTEST.C) passed all ten rounds on the MiSTer with `/NOOPTIMIZE` and `/OPTIMIZE`. The [build procedure](tests/CPUTEST/BUILD.COM) runs both variants.
- **4× retest.** VUPS and both CPUTEST builds (`/OPTIMIZE` and `/NOOPTIMIZE`) completed successfully at 4× on the MiSTer after the translation-buffer change. On `b7aac94` with FP750 both disabled and enabled, the 1×, 2×, 3×, 4× and Max runs measured 0.6, 1.2, 1.8, 2.6 and 3.4 VUPS. Both earlier 4× runs stalled. With FP750 disabled, the CPU recovered after a stall at PC 8044828E. With it enabled, switching to Max restored progress.

### Time-of-year clock

- The UBI scratchpad now takes MiSTer local time on cold load. Simulation covered invalid input, guest writes, resets, reloads and year boundaries.
- **MiSTer TODR readback.** On `6361e21` an MFPR program returned `C9B00E57` and `C9B00F40` about 2.3 seconds apart on 27 December 2026.
- **Simulated VMS cold boot.** Installed VMS 5.5-2 reached `Username:` without a date prompt and OPCOM reported 27-DEC-2026.

### Instruction handling and CMI

The [fault and interlock regression](tests/instruction_fault_tb.sv) runs in CI.
See the [engineering notes](docs/KA750.md#instruction-faults-and-cmi-locks) for scope.

- Routed nonkernel MFPR/MTPR and invalid processor register accesses to DEC fault entries. Added checks for ASTLVL, page-register writes, TXDB and diagnostic register access.
- Verified the reserved operand entry and preservation of registers and condition codes for E0–E7 register positions −1 and 32.
- Simulated a competing CMI lock requester, the 64 µs timeout, split unlock and second-page denial.
