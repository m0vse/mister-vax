# VAX for MiSTer changelog

Completed changes and verification milestones. See [TODO](TODO.md) for open work.

[Browse all 613 commits in the history snapshot](docs/COMMIT_HISTORY.md) through [`95465a0`](https://github.com/m0vse/mister-vax/commit/95465a070c3a1b02b6de25ef21c4341f2ad747c5). The index separates main, the TU58 tag and local branch history.

## VAXstation 3100 Model 30 · Unreleased

- Aligned the SPX pointer with VMS clicks and restored desktop tiles,
  clipped text and drag outlines. Verified FileView moves in both
  directions and opened Views before and after a move on 5.5-2.
- Fixed SPX FileView text runs, clipped window borders, title-bar
  button copies, scrollbar outlines and the missing hardware cursor.
  Verified the 1280 × 1024 desktop on MiSTer with VAX/VMS 5.5-2.
- Reached the SPX colour DECwindows login and FileView on MiSTer with
  VAX/VMS 5.5-2. Added queued drawing, FIFO threshold interrupts and
  palette updates. Desktop rendering remains incomplete.
- Removed automatic guest resets on SCSI image changes. Switching
  a dismounted image invalidates its cached sector. Firmware loading
  is available only before the first successful ROM load.
- Added SPX bitmap uploads and parameter registers used during
  OpenVMS shutdown. Tested masked writes and queue reset in simulation.
- Booted OpenVMS 7.3 on SPX with a separate serial login. Added
  eight-pixel scrolling transfers, separate refresh and scan interrupts,
  subword register access and handling for paused FIFO writes.
- Verified the SPX keyboard and firmware console on MiSTer. Fixed
  the FIFO 3 stall in the simulated OpenVMS 7.3 installer and added
  a queued glyph transfer test through the MiSTer DDR interface.
- Verified GPX colour DECwindows on MiSTer with 32 MiB, OpenVMS 7.3,
  TCP/IP Services V5.3 DHCP and simultaneous serial login. Session
  Manager and FileView moved cleanly and both menus responded.
- Added an experimental SPX build with a DDR framebuffer and a simulated
  full-frame check of the 1280 × 1024 Bt459 output.
- Verified the monochrome DECwindows Motif 1.2-6 login window and
  DHCP on OpenVMS V7.3 with 32 MiB on MiSTer. Use private macvlan
  mode for KA42 to avoid reflecting duplicate address probes.
- Fixed KA42 LANCE DMA and primary cache snooping above 16 MiB.
  A simulated controller reads the station address from the expected
  bank at all seven supported memory sizes.
- Check both secondary cache tags before refilling the CVAX primary
  cache. A simulated store across two lines could previously return
  stale bytes when the CPU read the untouched half of either line first.
- Drain incoming LAN frames while the KA42 receiver is stopped so
  broadcasts cannot stall the MiSTer Ethernet mailbox during boot.
- Fixed CVTGF operand decoding in the CVAX CPU. The VMS 7.3 startup
  test had treated the destination byte as a new instruction and halted.
  The installer now reaches standalone BACKUP in GPX simulation and
  on serial MiSTer hardware. The verified restore and second-stage
  DKA100 boot succeeded on MiSTer.
- Fixed the GPX FileView freeze by handling both halves of the VMS
  driver's control and interrupt register write. Verified two window
  moves and menu selection on MiSTer.
- Applied GPX destination clipping before framebuffer address wrapping.
  Forward and reverse transfers passed simulation with both memory
  backends. FileView still needs a hardware retest for text remnants.
- Latched GPX pixel completion for packed transfers. Added regression
  tests for the FileView transfer and a partial final read word.
- Allowed CPU and GPU traffic between GPX scanout bursts with priority
  for video when DDR responses slow down.
- Connected the SPGFX ROM, indexed framebuffer, Bt459 and transfer queues
  to the KA42 simulation. Added bus and raster tests.
- Added read-only GPX diagnostic samples for investigating a DECwindows
  window move that leaves the desktop unresponsive while TTA3 still works.
- Verified the GPX build on MiSTer. VMS 5.5-2 automatically booted
  from DKA100 to the colour DECwindows Start Session window at 1024 × 864.
- Cleared stale GPX FIFO interrupts when VMS publishes a new list.
  VMS 5.5-2 booted from DKA100 to the complete colour login window
  in simulation. The FPGA build met timing at 79% logic and 82% RAM.
- Fixed GPX indexed and reverse blits, plane routing, tiled backgrounds
  and display list ordering. VMS command replay now draws the colour
  DECwindows Start Session dialog.
- Added an isolated SPX accelerator simulation with tests for fills,
  overlapping copies, font expansion and memory stalls.
- Added [F12 memory selection](docs/ka42-disk.md#installed-memory) for
  4, 8, 12, 16, 20, 24 and 32 MiB. The default remains 16 MiB.
  Board simulation checked bank isolation, the monochrome framebuffer,
  execution in the highest bank and rejection of the first uninstalled
  address for each size. KA42-A V1.3 passed TEST B with 32 MiB in simulation.
- Fixed TSTB, TSTW and TSTL leaving carry set after an unsigned compare.
  This caused the GPX firmware to overwrite the first row on line feeds.
- Connected the [experimental GPX build](docs/cvax.md#experimental-gpx-build)
  to the option ROM, DDR3 framebuffer, palette and cursor. Added a diskless
  launcher and tests for scanout during CPU and graphics traffic. The
  separate GPX core met timing at 78% logic and 82% RAM blocks.
- Fixed a CVAX instruction fetch during a translation miss in the GPX
  console driver. The read-only VMS 5.5-2 installer now reaches the date
  prompt on MiSTer. Extended the diagnostic mailbox with the micro-PC,
  bus address and CPU fault flags.
- Separated GPX ID transmit and receive readiness so the VMS console
  driver can start a register load after firmware output. MiSTer booted
  VMS 5.5-2 from DKA100 to the separate serial login with GPX active.
- Fixed GPX console scrolling when the firmware programs an exclusive
  right edge of 1105 pixels. The physical display ends at column 1023.
- Added a [GPX diagnostic model](docs/cvax.md#gpx-and-test-4) and a
  separate [DDR burst reader](docs/cvax.md#framebuffer-bandwidth) tested
  with synthetic stalls. In an uninterrupted simulation, KA42-A V1.3
  printed `4...` at power-up and on rerun. TEST 50 reported
  `8PLN     0000.0001  V1.3`. The MiSTer console also passed TEST 4
  and reported the same status on two consecutive TEST 50 runs.
- Verified simultaneous SYSTEM logins on the monochrome DECwindows desktop
  and TTA3 on MiSTer.

- Booted [VMS 5.5-2 from DKA100](docs/ka42-disk.md#vms-on-the-workstation)
  on MiSTer with the new Monochrome launcher. Verified a SYSTEM session
  on TTA3, enabled DECwindows and checked cursor movement at the graphical
  login screen after a cold boot.

- Added [1024 × 864 Monochrome](docs/ka42-disk.md#monochrome) with
  two-plane cursor, LK201 keyboard and VSXXX mouse. DZ line 3 remains
  available as a separate serial terminal. The firmware now recognises
  both input devices in the local-console simulation and on MiSTer.

- [MONO TEST F](docs/ka42-disk.md#mono-and-test-f) passed at power-up on
  MiSTer and on five standalone runs with TEST 50 verification. The ROM
  booted VMS from DKA100 automatically with saved NVRAM. Modelled
  the diagnostic counter, DC503 cursor patterns, regions and test latch.
  The optional boot helper now leaves the boot-device question alone.
- Added [F12 console selection](docs/ka42-disk.md#f12-console-selection).
  Serial Console is the default. GPX and SPX keep the serial connection active.

- Connected SCSI-B to the shared DMA buffer and added a separate DKB0
  image slot with writes disabled by default. [TEST 6](docs/ka42-disk.md#scsi-b-and-test-6)
  passed at power-up and on six manual runs on MiSTer. Added tests for
  simultaneous transfers on A and B, write protection and readback.
- Verified [TEST C](docs/ka42-disk.md#dz-serial-diagnostic) on MiSTer with
  the local console selected. V1.3 reported success on all four DZ lines.
  Added a regression for both console settings and a read-only checker
  for the firmware status table. The normal build retains the serial console.

- Booted NetBSD/vax 9.5 on DKA0 and VAX/VMS 5.5-2 on DKA100 on MiSTer.
  Verified VMS multi-user shutdown and reboot. The serial console build
  includes persistent watch RAM and a diagnostic LED display.
- Added the 1 KiB CVAX primary cache and measured the effect on VMS with
  [VUPS+](bench/VUPS_PLUS.COM). Added KA750 comparisons for EMODF,
  EMODD, POLYF and POLYD.
- Discard stale prefetched instructions on committed control transfers
  and model a minimum ROM fetch time. Added a [V1.3 TEST 8 regression](docs/ka42-disk.md#interval-timer-and-instruction-fetch).
  The board simulation and MiSTer passed power-up TEST 8. All 13 manual
  reruns passed on MiSTer and TEST 50 reported `IT 0000.0001`.
  After booting VMS from DKA100 the scores held at 3.6 VUPS and
  3.56 VUPS+. CPU time for 9,000 iterations went from 64.77 to 64.67 seconds.

## [v0.1.1](https://github.com/m0vse/mister-vax/releases/tag/v0.1.1) · 29 December 2026

- The [DEUNA LAN helper](docs/deuna-receive.md) now separates combined TCP/IPv4 segments before handing them to the FPGA and requests a larger receive queue. Only `Scripts/ka750-tap` changes on installed systems. The RBF and Downloader INI are identical to v0.1.0.

## 29 December 2026

- On VAX/VMS 5.5-2 with UCX V3.3, raising the [TCP receive quota](docs/deuna-receive.md#ftp-uploads-on-vaxvms) from 4 to 16 KiB and reconnecting allowed an unrestricted FTP upload to complete. We saved the setting and confirmed a second upload of about 7.4 MB.

- **[VAX-11/750 v0.1.0](https://github.com/m0vse/mister-vax/releases/tag/v0.1.0)** is the first MiSTer core release. The [Downloader feed](release/) installs the tested RBF and Linux helpers. Users supply their own cartridges and disks.
- [VAX/VMS 5.5-2](docs/boot-evidence/df160ed/vms.txt) reached the login prompt on the same RBF at Max with 8 MiB and FP750 enabled. The clock supplied the date automatically. UCX activated FTP and TELNET.
- ULTRIX 4.5 reached the installer and ran on the KA750 in earlier testing. Sustained FTP transfers still need investigation on both operating systems.


- [MiSTer tapes 7 and 8](docs/boot-evidence/df160ed/) on KA750 df160ed recorded EVKAA pass messages 1 and 19. EVKAB, EVKAC, EVKAD and EVKAE all completed with zero errors. This clears the previous 49 EVKAC overflow trap errors on hardware.

## 28 December 2026

### KA750 instruction exercisers

- The [full EVKAC RTL replay](docs/boot-evidence/df160ed/EVKAC-simulation.txt) on df160ed completed all 98 tests with zero errors across both accelerator phases. The earlier ec58422 image reported 49 errors in simulation and on MiSTer.

- [MiSTer tapes 7 and 8](docs/boot-evidence/ec58422/) on ec58422 completed EVKAA pass messages 1 and 19 and clean EVKAB, EVKAD and EVKAE runs. EVKAC reached the end with 49 integer overflow trap errors.

- Tape 8 [EVKAC 7–10](docs/boot-evidence/df160ed/EVKAC-7-10-simulation.txt) and [29–34](docs/boot-evidence/df160ed/EVKAC-29-34-simulation.txt) completed with zero errors in RTL after enabling FP750 native integer overflow requests. Both focused runs cover both accelerator phases.

- Tape 7 [DIVP 153](docs/boot-evidence/4f9cf90/EVKAB-153-simulation.txt) and [EDITPC 161](docs/boot-evidence/ec58422/EVKAB-161-simulation.txt) each completed with zero errors in separate supervisor simulations. Fixed dividend length calculation, fill byte writes, zero padding and floating sign selection.

- [EVKAD](docs/boot-evidence/1cc1728/EVKAD-simulation.txt) passed all four tests in RTL simulation. Signed branches and JSR link selection eliminated the final 52 errors.
- [EVKAE](docs/boot-evidence/79a9de5/EVKAE-simulation.txt) completed all 11 tests without errors under the tape supervisor in RTL simulation.
- Corrected signed compatibility-mode multiply and divide dispatch and the CVTLP length check. The EVKAB replay starting at 154 reached 161 before reporting an error.
- Corrected the backward MOVC3 restart rotation and checked for the old parity-valid transcription.
- Fixed compatibility-mode XOR carry, ADD width and previous-space stack operations.
- Enabled ADDD2 autoincrement destinations with an eight-byte register update.

- Distinguished instruction-buffer stalls from translation faults during trace delivery.
- Corrected EMUL and ROTL flag updates and illegal operand dispatch.
- Added compatibility-mode regressions for pointer width, addressing, shifts and arithmetic flags.

### Disk write completion

- Verified the remounted MiSTer CIFS share with `cache=none,strictsync`.
  Two independent scratch runs preserved all 3,584 neighbouring sectors
  and wrote all 512 target sectors correctly per run. The previous disk
  still contains damaged file data despite valid file header checksums.

- Fixed false completion on an interrupted final byte in the shared DU/DB
  image adapter. Added two-drive MSCP WRITE and ERASE regression coverage.
  See [write path and limitations](docs/KA750.md#interrupted-disk-writes-and-rms-integrity).

### VMS MONITOR and instruction diagnostics

- Fixed the byte-width check for INSV and deferred EMUL destinations. The
  MONITOR SYSTEM and MONITOR PROCESSES instruction sequences passed with
  synthetic and board control stores. Both commands subsequently ran on
  the MiSTer under VMS V5.5-2 with the 03087e2 image.
- [Ran EVKAA through EVKAE and EVKAM on the MiSTer](docs/boot-evidence/dd4d675).
  EVKAA printed two pass messages. See the transcripts for individual results.

### Tape 5 and VMS on the same KA750 image

- Added M9313 exerciser transfers, external cache invalidation on unanswered writes and interrupt acknowledgement during machine-check entry. Replaced pseudorandom TB group selection with a model of clock extensions and blocked instruction fetches.
- [ECKAL V3.4](docs/ECKAL.md) reached end of pass at normal serial timing with 8 MiB and 50 NPR writes. Accelerated tape runs completed eight passes each at 2 and 8 MiB. On MiSTer the same RBF completed two consecutive ECKAL passes at each size, full DPM and MIC passes, the tape 6 directory check and repeated EVKAA completions. VMS 5.5-2 reached login with UCX running. [All seven boot captures](docs/boot-evidence/bf69d24/) include readable transcripts and checksums.

### VMS and diagnostics on the same KA750 image

[13420e7](https://github.com/m0vse/mister-vax/commit/13420e7) passed [CI](https://github.com/m0vse/mister-vax/actions/runs/52213622055). The DE10-Nano ran the following checks at Max with 8 MiB and FP750 enabled, using one RBF throughout.

| Check | Result |
| --- | --- |
| [Tape 1](docs/diagnostics/13420e7-tape1.txt) | Plain DI completed 01–E8, including the FP750 tests. |
| [Tape 2](docs/diagnostics/13420e7-tape2.txt) | Plain DI completed 01–92, including both L0016 arrays and test 81. The preceding 6d623ea build also passed at 2 MiB. |
| Tape 5 | ECKAL halted at 103B/06 on this earlier image. Fixed in bf69d24. |
| Tape 6 | Diagnostic Supervisor 6.14 reached DS> and listed five files. |
| Tape 7 | EVKAA V7.2 reported repeated completed passes. |
| Boot C | VMS 5.5-2 reached serial and Telnet login prompts. JOB_CONTROL reported a missing QMAN$MASTER.DAT during startup. |

The VMS failure occurred when the CPU took an interrupt during a translation miss. Two parity-valid transcription errors confused ACV entry 0FB0 with rollback entry 0F80. The repaired control store follows IANDE.MIC pp. 944 and 957. The CPU now selects the interrupt microvector after rollback outside the normal instruction dispatch window (KA750 TD table 2-61). The store also corrects WDR_WB.UR at 072A–072F (p. 463).

This composite uses recovered CMT098 rows and base PROM fallback. It reports 5E. Quartus used 27,490 ALMs with minimum setup slack +0.005 ns on the HDMI PLL and zero unconstrained clocks.

- Store SHA-256 `894d391a0e2455e801e0820b372115c119fde5a5ed9f28275aaa370934819409`
- RBF SHA-256 `0fa3b7a3d0e6ccacebcdc7a113fc3439e73ff1a83b1876e6a0a911f795f349a3`

### Earlier base PROM tests

The independent KA750 at `def668f` completed both original cartridges on the DE10-Nano. Each run began at Halt with Ctrl-D, `TE/C` and plain `DI`, then reached `END OF PASS 01` and returned to `MIC>`. Settings were Max, Local, boot C, 2 MiB, PCS installed and FP750 enabled.

| Original cartridge | Tests in order | Serial evidence |
| --- | --- | --- |
| BE-S029O-DE | 01–E8 (232) | [DPM V09.01](docs/diagnostics/def668f-tape1.txt) including DE–E8 with the accelerator |
| BE-S030M-DE | 01–92 (146) | [MIC V07.03](docs/diagnostics/def668f-tape2.txt) with both arrays complete and optional WCS absent |

- Corrected [L0008-YA W1 read selection](docs/ECKAB-068.md) and verified the original test 68. Forced reads of the base control store now return microcode revision 5F in B4.
- Quartus seed 3 used 27,611 ALMs and 1,573,985 RAM bits. Worst reported slack was +0.209 ns with zero unconstrained clocks. RBF SHA-256 `e0df7fdfc87467664ac1e85873b4069ed192698591b3d20b213a45c89cbc076f`.
- The serial captures omit carriage returns and ACK control bytes. Check either with `python3 tools/check_di.py 1 docs/diagnostics/def668f-tape1.txt`, changing both occurrences of 1 to 2 for tape 2.

## 27 December 2026

- The independent KA750 ran ECKAB DE–E8 with the FP750 enabled through the original monitor in RTL simulation. Updated EMODF product splitting, condition code reads and FPA service handling. This was a selected range.
- Added complete local PROM import, banked parity scanning and a regression for the two-address stop delay. ECKAB DC and 06 passed individually with the full PROM. [PCS test 068](docs/ECKAB-068.md) remains open on original media.
- Restored the full compatibility-mode OSR byte per DEC table 2-8. The monitor passed tape 1 71–7A and tape 2 61–65 on RTL revision `f0a4993`. Added DPM19 instruction-size and idle accelerator condition code regressions.

- Documented the VMS 5.5-2 login prompt on MiSTer ([`a93595a`](https://github.com/m0vse/mister-vax/commit/a93595acdf9a27f2209dd40594e24398c8227bae)) and published the licence for original project code ([`9a569a8`](https://github.com/m0vse/mister-vax/commit/9a569a850038fdda7c76d9acb42bc569447c5da5)).
- Corrected MOVAL and MOVL retries when translations collide and suppressed redundant translation after split transfers ([`01c91c4`](https://github.com/m0vse/mister-vax/commit/01c91c4e12c6a3dec0688292d51f3e0485241300), [`e9c914a`](https://github.com/m0vse/mister-vax/commit/e9c914a4ca8f8935e87dc84573f5dd15534dfc67)). Recorded the 4× retest in [`1b15aa5`](https://github.com/m0vse/mister-vax/commit/1b15aa5144f3520311ff8140388462926493a713).
- Restored cartridge labels inside the TU58 slot ([`71e905c`](https://github.com/m0vse/mister-vax/commit/71e905c579161c25afb211455f82633eb65bbce5)) and seeded the time-of-year register from the MiSTer clock ([`6361e21`](https://github.com/m0vse/mister-vax/commit/6361e213e650cfc4f86d945d66ce3c6449b3c167)).
- Connected the maintenance clock, diagnostic store and bus probes to the independent KA750 ([`771aa97`](https://github.com/m0vse/mister-vax/commit/771aa97433d56cb2cb8201b9088c7a0c5abb8980), [`d707b7f`](https://github.com/m0vse/mister-vax/commit/d707b7ff4485bbfa746924c645e5be19442db218)). Extended coverage to scratchpad transfers, shifts, cache errors, traps and translation-buffer readback ([`1372b36`](https://github.com/m0vse/mister-vax/commit/1372b36f123a0b84bc650c57c43c3da8f6b769d5), [`160c08e`](https://github.com/m0vse/mister-vax/commit/160c08e84ec95029be1948770b03c8a721a4a0a0), [`37be5fd`](https://github.com/m0vse/mister-vax/commit/37be5fd4284055e7de0711f24948a75751dddd23)). The hardware survey below predates those last two changes ([`ad0be88`](https://github.com/m0vse/mister-vax/commit/ad0be8844c98fde6ea34b54a2fb31f87602c99c4)).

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

## 26 December 2026

- Promoted the independent KA750 to main ([`d250eb5`](https://github.com/m0vse/mister-vax/commit/d250eb5085cd9875f5f9356051e6fe5441ed6128)). Added RH750 mapped DMA and DBA0 boot tests, exercised panel and console boot selection, and supported read-only CD images on DUA1 ([`4582d80`](https://github.com/m0vse/mister-vax/commit/4582d801b61534ab417b62ca78a720c77943381a), [`e83049c`](https://github.com/m0vse/mister-vax/commit/e83049c2818cacd5dd0ddd56d52b7b0ffd6b5076), [`845aa02`](https://github.com/m0vse/mister-vax/commit/845aa0238059ad43ed4c37cc9bf14e69f571969b)).
- Extended FP750 execution to F and D arithmetic, comparisons and conversions ([`4b9ccfa`](https://github.com/m0vse/mister-vax/commit/4b9ccfa565b0d5b8b2f4d57269fe0255f3253675), [`1e90e30`](https://github.com/m0vse/mister-vax/commit/1e90e30987cf2be0aff18b89ce3dd375e3e2cbfc), [`e7ea9a3`](https://github.com/m0vse/mister-vax/commit/e7ea9a3037615579ec9dd28f45b9164e562a9aec)). Added reset-time FP750 selection and calibrated the 1× through 4× settings alongside Max ([`d948ea6`](https://github.com/m0vse/mister-vax/commit/d948ea6f037ea2c2e495d144bbd2e59e61e14cc2)).
- Extended the VMS 5.5-2 installation replay through AUTOGEN SETPARAMS ([`9ac8148`](https://github.com/m0vse/mister-vax/commit/9ac81480cb71af65ebd11307bc7c26897ee25a9e)).
- Implemented DEUNA descriptor DMA, internal loopback and multicast filtering ([`31663e9`](https://github.com/m0vse/mister-vax/commit/31663e9290cbb7c0da2b4aef1bb5dd564e0b58d3), [`23a9075`](https://github.com/m0vse/mister-vax/commit/23a9075bf356c73f208b17ab8b2828cc4c02153d), [`d108675`](https://github.com/m0vse/mister-vax/commit/d108675af1433f35e1ad30b7cb83064dc8742a27)). Connected the DDR mailbox to Linux TAP, added SSH snapshots and LAN access, and corrected reflected address probes with stock MiSTer Main ([`5ca2444`](https://github.com/m0vse/mister-vax/commit/5ca244438d00f5e38ec26cf75cf609a8b7b07ff3), [`eac4e9e`](https://github.com/m0vse/mister-vax/commit/eac4e9e8e24249d22c6bd7d6c3f6656d1847b880), [`c4c2cd3`](https://github.com/m0vse/mister-vax/commit/c4c2cd3bd54b1ba2b0b625f786f4bdff5e03d5f5)).

## 25 December 2026

- Read PCS750.BIN into DDR3 and exercised VMB through UI750 and UDA50 initialization, mapped DMA and the first MSCP poll ([`4e1298b`](https://github.com/m0vse/mister-vax/commit/4e1298b99fb93c7dc9d0a663fde3333a82f94633), [`4a0f1f9`](https://github.com/m0vse/mister-vax/commit/4a0f1f9841be81aafc6ac2b7c94b431983321fdb), [`001468e`](https://github.com/m0vse/mister-vax/commit/001468e6d091e59a6378690e0c015143b4814e53)).
- Reached SYSBOOT.EXE on DU0, restored process context and exercised page faults, exceptions and the VMS date prompt ([`c56349a`](https://github.com/m0vse/mister-vax/commit/c56349a4f9a37042ab3cc59353c3fa5774427cb8), [`dfd6791`](https://github.com/m0vse/mister-vax/commit/dfd6791c9e3258c510566203e27609ef4b7c4916), [`109ceba`](https://github.com/m0vse/mister-vax/commit/109ceba1e796775d98d46d1be874539f9fb92954), [`f42dc23`](https://github.com/m0vse/mister-vax/commit/f42dc23f73d4503c6006439e037776c2dec4d67d)).
- Expanded character translation and packed decimal operations ([`4ae84de`](https://github.com/m0vse/mister-vax/commit/4ae84dedfe3fff2cee965e826d9f335c4f7cb4ac), [`c7cb775`](https://github.com/m0vse/mister-vax/commit/c7cb7757e57f28b4c8fc7c4d9808d0de068dc3b4), [`5491f3f`](https://github.com/m0vse/mister-vax/commit/5491f3fb3cdf3c009c667733b4e1d22dcdac4ca6)). Compared a copied extent after VMS BACKUP and implemented MSCP ERASE for library restore ([`ba349e8`](https://github.com/m0vse/mister-vax/commit/ba349e8f574384f267c2e94adb424ef099818c80), [`d50ec70`](https://github.com/m0vse/mister-vax/commit/d50ec70dc63b21555291a865b5432ea1547fed2f)).
- Restored the front panel above the independent CPU’s serial display ([`4d9beb7`](https://github.com/m0vse/mister-vax/commit/4d9beb787a86772e8706ce6e11204c06edd24c47)).

## 24 December 2026

### Independent KA750

- Started the standalone implementation with microtraps, a two-way translation buffer, status tests and six-bank control-store sequencing ([`444bef9`](https://github.com/m0vse/mister-vax/commit/444bef989d8134218a6edba85ce55b66a6e94dcf), [`52a129b`](https://github.com/m0vse/mister-vax/commit/52a129b6b6ec9d6d8aa07392345c706b325b18c3)).
- Ran register instructions, counted loops and memory transfers from serial deposits ([`85d91c3`](https://github.com/m0vse/mister-vax/commit/85d91c36c8369f3f80a510473d95f41442a063c3), [`de0f460`](https://github.com/m0vse/mister-vax/commit/de0f460b0fef2f4dda1bec6637d58c5de8ac963d), [`9fc3769`](https://github.com/m0vse/mister-vax/commit/9fc37694fc57a2f52878607b8d6c8c743658f543)). Connected the write-through cache to DDR3 and tested cold reset through instruction fetch ([`df555bb`](https://github.com/m0vse/mister-vax/commit/df555bbdda84ede0b1d3c8862e156131810257b9), [`2e87a8d`](https://github.com/m0vse/mister-vax/commit/2e87a8d07222f92ff05ec7d329a057d96ad4c160)).
- Added boot-switch selection, the DEC memory search and TU58 sector streaming that allows cartridge changes without resetting the CPU ([`ab96438`](https://github.com/m0vse/mister-vax/commit/ab964380a6327d3f4d1c326c1ccb03887ae7fc9f), [`b0c6c08`](https://github.com/m0vse/mister-vax/commit/b0c6c081ce975f45189b7e171e46e5b7ccebb0b8), [`0a5dd8c`](https://github.com/m0vse/mister-vax/commit/0a5dd8c721c898598d599ba3ec356bde7e46c363)).

### Earlier CPU

- Local commit `8b2edeb` recorded full hardware DI passes on both cartridges with the earlier CPU. The independent KA750 needs its own uninterrupted passes. See [open diagnostics work](TODO.md).

## 23 December 2026 · Earlier CPU

- Recovered integer IRDX tables and tested execution from ROM ([`9d11672`](https://github.com/m0vse/mister-vax/commit/9d116728852c48f10b44f32b5bcafb78908a056a)).
- Verified the RDM firmware, corrected 8085 interrupt and UART handling, booted the monitor from emulated TU58 in CI and integrated it into MiSTer ([`507518b`](https://github.com/m0vse/mister-vax/commit/507518be1312b1bafeef819b6a5d9b82dec228ec), [`e856be8`](https://github.com/m0vse/mister-vax/commit/e856be852e908c52268ff7210f8f159125e44d7d), [`9acf4b5`](https://github.com/m0vse/mister-vax/commit/9acf4b57c007507705cf033a83e0d8dec2cdc59e), [`270b373`](https://github.com/m0vse/mister-vax/commit/270b373de12ccc993f759177a6b751bb96ebfa5d)).

## 22 December 2026 · Earlier CPU

- Ran 06B on the connected DPM and MIC and verified ROM initialization with the DC617 IRD counter ([`7b4ad0e`](https://github.com/m0vse/mister-vax/commit/7b4ad0e9e3bc63ce8bc6e5e22d1a2af99edb6441), [`6039a8a`](https://github.com/m0vse/mister-vax/commit/6039a8af7432679a9eff01af7ba7dca46bdf1cf3)).
- Implemented front-panel controls and video, then packaged a MiSTer image with readback files and a test guide ([`f0f94ca`](https://github.com/m0vse/mister-vax/commit/f0f94ca86ff9f84c573dc002614a6c60919420e2), [`0f0cd68`](https://github.com/m0vse/mister-vax/commit/0f0cd680633ebda548cd56af0b5a7af190132f8a)).

## 21 December 2026 · Project start

- Established the investigation and CI baseline ([`c1a2840`](https://github.com/m0vse/mister-vax/commit/c1a28403c0eed68325dca39f180b18028401f929)). Ran the original TU58 WBUS diagnostic against RDM register logic and added the six-pattern long-literal integrity test ([`da2221b`](https://github.com/m0vse/mister-vax/commit/da2221b40837ca6bf790ba37d77d1f83a1082466), [`ad93426`](https://github.com/m0vse/mister-vax/commit/ad934269454a26d3928f142c082206b3466eea17)).
