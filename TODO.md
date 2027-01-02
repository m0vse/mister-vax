# VAX for MiSTer project tasks

See the [changelog](CHANGELOG.md) for completed work and test results.

## VAXstation 3100 Model 30

- [ ] Compare CVAX branch, ROM and RAM refill timings with hardware. Use
  [TEST 8 and VUPS+](docs/ka42-disk.md#interval-timer-and-instruction-fetch)
  as regression checks. Measure cache hits and misses separately.
- [ ] Measure long-term VMS clock drift against a host reference under
  idle and busy conditions. The short benchmark check covers 105 seconds.
  Investigate the startup process reporting an elapsed time dated
  17-NOV-1858 after the power outage on both serial builds.
- [ ] Trace why V1.3 `SHOW DEVICE` lists only A even though
  [TEST 6](docs/ka42-disk.md#scsi-b-and-test-6) passes and `B DKB0`
  reads the image. Test guest discovery, writes and bootable media on B.
- [ ] Verify the millisecond scale inferred for the [MONO diagnostic
  counter](docs/ka42-disk.md#mono-and-test-f) against a KA42-A board.
- [ ] Test the DZ Field Service exerciser with external loopbacks on the
  communications and printer ports.
- [ ] Investigate the T 60 communications-port loopback requirement.
  T 61 fills the 1024 × 864 display on MiSTer.
- [ ] Verify physical mouse tracking, all three buttons and keyboard
  repeat in a DECwindows desktop session with TTA3 logged in concurrently.
- [ ] Verify the [F12 RAM sizes](docs/ka42-disk.md#installed-memory) on
  MiSTer, including LANCE DMA in both banks with a 32 MiB guest.
- [x] Add a DDR-backed GPX drawing engine, scroll unit and scanout.
- [ ] Measure [scanout bandwidth](docs/cvax.md#framebuffer-bandwidth)
  and underflow under load. Check the real GPX timings and comparator outputs.
- [x] Fit a separate GPX build and check timing.
- [x] Verify TEST 4 and repeated TEST 50 with full-width scrolling on MiSTer GPX.
- [ ] Investigate [slow DKA100 sequential writes](bench/disk-io.md).
  GPX 23 measured 265 kB/s for 16 KiB file overwrites versus 1,049 kB/s
  for device reads. Compare local storage with SMB, profile time spent
  in VMS, the FPGA and MiSTer Main. Grouping up to eight sectors improved
  SPX file overwrite throughput by 53%. Investigate single-sector latency
  and measure paging under load.
- [ ] Trace [VMS SCSI probe delays](docs/ka42-disk.md#openvms-selection-delays).
  SPX111 returned 0x40 on both buses without target BSY. Trace ICR
  writes through selection failure and the MONITOR BUSY interrupt.
- [ ] Fix DKB0 multi-sector read corruption on MiSTer before using it for installs.
  GPX 23 and OpenVMS 7.3 reported BADSECSYS/BADIRECTORY on VAXVMS073.
  The Phase IV PCSI description had bad bytes at offsets 512, 1024 and
  1536 despite matching host and MiSTer image hashes. On DKA0 the
  same kit proceeded past parsing into installation. Compare the two
  controllers from LBA 101418. Check for stale byte zero after refill,
  including the synchronous RAM inferred on B. Add a non-blank multi-sector
  regression and verify a normal read-only mount and PCSI validation.
- [ ] Verify on MiSTer that a dismounted DKA0 image can be changed without resetting the guest or interrupting DKA100 writes.
- [x] Boot VMS 5.5-2 from DKA100 and verify the TTA3 login prompt with GPX.
- [x] Boot DKA100 to the colour DECwindows Start Session window in GPX simulation.
- [x] Verify the complete colour login window on MiSTer after booting DKA100.
- [x] Log in to GPX DECwindows and verify pointer motion alongside TTA3.
- [x] Fix the FileView hang and verify repeated moves and menu selection on MiSTer.
- [x] Boot OpenVMS 7.3 with 32 MiB on GPX, log in graphically and over TTA3, move FileView and open Views.
- [ ] Check GPX text clipping at the bottom of FileView and the residual strip after a move.
- [x] Test [SPX](docs/cvax.md#spx-accelerator) fills, copies and glyph expansion in isolation.
- [x] Connect the SPX framebuffer, Bt459 and option ROM to the KA42 simulation.
- [ ] Implement Bt459 video signature accumulation for the SPGFX pixel tests.
- [ ] Pass SPGFX V1.3 TEST 4 and verify TEST 50 in the KA42 simulation.
- [x] Connect SPX to the MiSTer DDR bridge and video output in simulation.
- [x] Verify the 1280 × 1024 SPX console and keyboard on MiSTer.
- [ ] Resolve the SPX power-up errors in TEST 8 and TEST 4.
- [x] Boot OpenVMS 7.3 on SPX and log in over TTA3 on MiSTer.
- [x] Resolve the [SPX 32 × 14 transfer](docs/cvax.md#spx-accelerator) that stalls the X server.
- [ ] Check the SPX queue after stopped FIFO uploads and the shutdown
  wait following volume dismount with an active display transfer.
- [x] Verify [SPX colour login](docs/spx-decwindows.md) and simultaneous TTA3 on 5.5-2.
- [x] Restore FileView filenames, window decorations and the SPX pointer.
- [x] Verify SPX pointer alignment, FileView moves, repainting and Views on 5.5-2.
- [ ] Exercise longer SPX desktop sessions, scrolling and resizing on 5.5-2
  before testing the SPX desktop on OpenVMS 7.3.
- [ ] Measure SPX console scrolling and compare idle desktop VUPS+ with GPX.

## Hardware verification

- [ ] Trace NetBSD 11 VAX boot from CON03 with R5=8 on DUA1. At 14 MiB the RTL replay with R5=8 first raises a write error at PC 007D184C, MOVB to 8000077C. The board repeatedly reports vector 60, IPL 29. Check physical address masking and MMU state.

- [ ] Test the [Downloader installation](release/) on a spare SD card with stock Main. Check the menu, tty2rpi, launcher permissions and upgrade from a previous core with existing media.

- [ ] Restore affected VMS runtime, DEC C and Pico files from verified sources. Recheck RMS integrity, run the DEC C IVP and rebuild Pico. Confirm the [mount](docs/KA750.md#mister-cifs-partial-page-corruption) after the next cold boot. Investigate host write error propagation separately using disposable media.

- [ ] Investigate Max-speed VUPS on MiSTer. `b7aac94` scored 3.4 and `03087e2` repeatedly scored 3.2. The [DCL benchmark](https://emu-vm.com/download/vups-com-benchmark/) rounds each sample in 0.2 VUP steps. Record raw CPUTIM deltas for equal loop counts with identical RAM, FP750 and VMS settings. Isolate MS750 ECC in simulation before attributing the change to it. The initial board stress loop took 46,491 clocks at Max both ways. Compare cache misses and partial writes under a DCL workload. Verify any optimisation preserves correction, error reporting, diagnostic modes and double-error write inhibition.

- [ ] After the [standalone tape 7 and 8 passes](docs/boot-evidence/df160ed/), run EVKAM under the online VMS diagnostic supervisor. Check the CALLS target 7FFEDEF0 before attributing the standalone NXM to RAM.

- [ ] **M9313 remaining functions.** Check parity injection, the optional PROM and interrupt arbitration with simultaneous UNIBUS requests against the print set.
- [ ] **Boot with the unmodified base PROM.** The working 13420e7 image uses a composite store. Investigate the 0840/0841/17E0 loop on def668f with the full 5F PROM. At VA F30FBC the counter reaches zero and branches to 17E1, then returns to 17E0 and underflows.

- [ ] **FTP follow-up.** After the next VMS restart, verify the [saved 16 KiB receive quota](docs/deuna-receive.md#ftp-uploads-on-vaxvms) is active. Investigate why the UCX read stalled with a full 4 KiB socket. Check file hashes after binary transfers and retest ULTRIX with the updated helper at 512, 1,024 and 1,460-byte MSS. Check for remaining losses downstream of the mailbox. During an active-mode ASCII upload from RetroNAS to UCX 3.3, the client timed out waiting for the final FTP reply for `BROWSE.C` (36,816 bytes). The VAX still answered ping. The transfer succeeded after changing pacing, timeout and retry behaviour together. Reproduce with the original 30-second timeout, then vary pacing and timeout independently. Compare the FTP replies and TCP retransmissions with DEUNA ring progress, interrupt delivery, LAN helper drops and UCX logs. Verify file contents after each run and add a regression if the fault is isolated to RTL.
  - ULTRIX 4.5 on ec58422 also stalled during active binary FTP via de0 and ka750-tap --macvlan. Unpaced transfers of a 29,696-byte date executable with 1,024-byte MSS stalled at 7,168 and 8,192 bytes acknowledged. RetroNAS reported retransmissions and a 16,384-byte window. Ping still worked.
  - The same file transferred with 512-byte MSS and writes, TCP_NODELAY, 9 ms pacing and about 2 KiB outstanding. Vary one factor at a time. Trace the helper, mailbox, DEUNA RX descriptors, DMA completion and interrupts. GRO loss was reproduced at the helper. ULTRIX confirmation remains outstanding.
- [ ] **Translation-buffer retries.** Check for repeated MOVAL and MOVL stalls under varying memory timing after `01c91c4`.

- [ ] **FP750.** Complete the fraction register controls and verify accelerator detection and arithmetic with the original diagnostics, both installed and absent.

## Diagnostic coverage on the current KA750

- [ ] **Bus and trap paths.** Audit MP01024 MIC04 E44/E84, UBI15 E16 and DPM21 against the 40 VBUS bits. Check the RDCTRL halt enables, CSTRP retention and explicit strobe priority against ECKAA pp.41 and 197. Recheck DPM 66, 68, C2–CD and MIC 1F, 22 and 7A together.
- [ ] **Address and cache paths.** Verify tape 2 parity injection on reads and writes, including the missing machine check at 4D. Recheck tag validity and the longer march tests in sequence.
- [ ] **Dispatch and status.** Check DC629 flags, DC610 branches and DC621 dispatch together. Recheck interrupt priority and arithmetic trap delivery in the same session.

## Hardware fidelity

- [ ] **Measure ADK stall timing.** Compare the [blocked-refill approximation](docs/ECKAL.md) against DC626 REPLACE and DPM17 B CLK/M CLK traces for misses, retries and split fetches. Recheck the DEC C workload at 4× and Max on hardware.
- [ ] **Clock on hardware.** Compare MiSTer `date` and VMS `SHOW TIME` after a cold load, and repeat across New Year with a previously used disk.
- [ ] **Cold control store.** Verify the reconstructed 0F59 branch against original unpatched ROM evidence and check L0008-YA startup and subsequent PCS loading separately.

## Instruction handling
- [ ] Trace exception delivery through SCB entry and restart for the [fault and interlock cases](tests/instruction_fault_tb.sv). Check lock recovery after a denied page with a second master connected. The MiSTer currently has one lock requester.

## Instruction verification

These are gaps in test evidence. Some paths may already work. Close each item with a regression and fix any discrepancies it exposes.

- [ ] **Integer traps.** Enable integer overflow trapping (IV) for arithmetic, shifts and conversions, including CVTPL and floating-to-integer conversions. Follow DIV and EDIV divide-by-zero through the handler. Check writeback, trap code, saved PC and PSL in the [arithmetic bench](tests/arithmetic_tb.sv).
- [ ] **Packed decimal.** Exercise mapped DIVP probes, further EDITPC patterns and MOVP lengths beyond three digits. Check decimal overflow trapping (DV), MOVP fault restart and CVTPL recovery through the page-fault handler.
- [ ] **Floating point.** Exercise D-floating exponent overflow and underflow on add, subtract, multiply and divide. Check fault restart and additional memory destinations with the accelerator enabled and disabled.
- [ ] **Addressing.** Extend the [destination tests](docs/KA750.md#instruction-coverage-snapshot) beyond the sampled combinations. Check PC destinations and illegal forms, mapped PUSHR faults and word-sized memory masks, including register rollback.
- [ ] **Virtual memory.** Add successful P1 stores, invalid-page PROBER/PROBEW restart, speculative fetch faults and full recovery of split MOVQ writes. Verify both pages and check for duplicate writes in the [mapping bench](tests/mapping_tb.sv).
- [ ] **Strings.** Add backward overlapping MOVC3/MOVC5 fault restart and interrupt-driven restart of move and compare loops. The [string bench](tests/string_tb.sv) already covers forward byte and longword fault recovery, CMPC3/5 and MOVTC/MOVTUC restart.
- [ ] **Privilege transitions and interrupts.** Exercise CHMx stack-probe failures and interrupt-stack halts, AST and PME effects, and competing device interrupts during restartable instructions. Verify stack selection and REI resumption.
