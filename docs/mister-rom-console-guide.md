# VAX-11/750 MiSTer — original ROM console

Image: `@REVISION@`
Verified build: [CI run](@CI_URL@)
Core file: `@RBF@`

## Install and start

1. Extract the ZIP. Copy `_Computer` and `games` into the root of the MiSTer
   SD card, keeping existing files.
2. Select the supplied VAX750 RBF in the Computer menu.
3. In F12, set Key switch **Local**, Boot device **A**, Power-on action **Halt**.
4. Choose **Start VAX ROM console**. The menu closes automatically.

The original front-panel artwork stays at the top. Below it is a scrolling
terminal. After initialization, the actual CPU ROM should print:

```
00000000  03
>>>
```

This prompt comes from the unchanged VAX microcode. It is not a host-side
command interpreter. No extra ROM file needs loading. External SDRAM can
remain installed; this bring-up uses FPGA on-chip storage.

[Combined panel and original-console preview](guide/rom-console-screen.png)

## Interact with CPU registers

Type these commands on the MiSTer keyboard, pressing Return after each:

```
D/G 0 12345678
E/G 0
D/G 1 89ABCDEF
E/G 1
```

The examine commands should print:

```
      G      00000000      12345678
      G      00000001      89ABCDEF
```

Each command also returns the `>>>` prompt. These are actual CPU registers,
written and read through the original console microcode. Repeat `E/G 0` to
check that writing R1 preserved R0. Power-up register contents are unspecified;
always deposit before checking a particular value. Backspace and Ctrl/U can
edit/cancel a line. Shift and Ctrl keys are passed through the local terminal.

## Reset and diagnostics

**Core Reset (service)** leaves the console and returns to the readable
hardware diagnostic screen. **Start VAX ROM console** starts a fresh terminal
session and reruns console initialization. The console also stops when a
register-write file is loaded or CPU smoke tests are selected.

**Run CPU smoke tests** executes the existing six original microprograms.
Expect green **PASS — ALL 54 COMPARISONS**, CPU HALTED, and WH `0000FFFF`.
This remains a datapath smoke test, not the complete VAX CPU self-test.

The optional six `.RDM` CPU programs and eight register-inspection files are
included under `games/VAX750/Diagnostics/`. To check the panel reset lock:

1. From Local, service-reset and load `CPU/literal-aaaaaaaa.RDM` through
   **Load register writes**. WH should be `AAAAAAAA`.
2. Panel Reset in Local should clear WH. Reload the file after service Reset.
3. Choose Secure, then Panel Reset. WH should remain `AAAAAAAA`.
4. Service Reset must still clear WH while Secure. Off must extinguish POWER
   and hold the CPU reset; the MiSTer display remains available.

## Scope of this image

This is a maintenance entry to the real console: the original ECKAA
CMI-disable helper and ROM IN.INIT run, then the console's original entry point
is invoked. Full power-up microverify and memory sizing have not run.

CMI main RAM, boot devices, full UBI interrupts, PCS and remote diagnostic
transport remain unimplemented. Use `/G` register commands for this image.
Memory EXAMINE/DEPOSIT, START, CONTINUE and BOOT can stall on the missing
hardware; service Reset recovers. External UART routing is not implemented.

CI checks the real keyboard/ROM/CPU/console/terminal path, register round trips,
existing diagnostic comparisons, synthesis and analyzed internal timing. It
has not tested this RBF on a physical MiSTer. I/O timing against physical
peripherals remains incomplete; this is an experimental test image.

If the console fails, record the exact RBF name, panel lamps and last output
before resetting. If smoke tests fail, record the address, mask, expected and
received values on screen. Fill in `TEST-RESULTS.md` for a hardware report.

## Verify the download

From the directory containing the ZIP:

```
shasum -a 256 -c mister-vax-test-@SHORT@.zip.sha256
```

After extracting, enter the package directory and check its files with:

```
shasum -a 256 -c CHECKSUMS.sha256
```
