# VAX-11/750 MiSTer test image — readable console

Image: `@REVISION@`
Verified build: [CI run](@CI_URL@)
Core file: `@RBF@`

## Start

1. Extract the ZIP and copy its `_Computer` and `games` folders to the root of
   your MiSTer SD card, preserving existing files.
2. Load the supplied VAX750 RBF from the Computer menu.
3. Press **F12**. Set Boot device **A**, Power-on action **Halt**, Key switch
   **Local**, then choose **Core Reset (service)**.
4. Close the OSD. The front panel stays visible at the top. A readable
   diagnostic console is below it; there is no separate Display selection.

The existing panel artwork is preserved. The ROM is embedded. Your SDRAM
module can remain installed; these tests use on-chip storage.

## Run the CPU checks

Open F12 and choose **Run CPU smoke tests**. The menu closes automatically
and the result appears below the panel.
No diagnostic file selection or manual bit counting is needed.

Expected result:

- **PASS — ALL 54 COMPARISONS** in green.
- **CHECKS 54 / 54**.
- CPU **HALTED**, with captured **WH 0000FFFF** after the final pattern.
- ERROR lamp clear, with no PARITY ERROR message.

[Combined-screen preview from the actual RTL](guide/console-screen.png)

The action resets the CPU integration boundary, loads and executes the same
six original long-literal microprograms used by the verified register tests,
and compares actual RDM register readbacks. Expected values are used only by
its comparator. They are not supplied as CPU results. The checks cover the
six data patterns, stopped state, execution pointer and trace address.

Run it again to check repeatability. Service Reset clears the result and
returns the console to READY. If you get **FAIL**, record the displayed
address, expected value, received value, mask, CS and parity state before
resetting. A readback-fault injection must produce FAIL in the CI regression.

This is a CPU datapath smoke test. A complete CPU self-test, real VAX console
firmware, terminal prompt and operating-system boot are still unimplemented.
The gray RUN lamp represents unavailable console program-mode state; the
console's CPU HALTED/RUNNING text shows the actual clock state.

## Check the panel

Use F12 to cycle the boot and action selectors. Their highlighted positions
should change while the console remains visible. Those contacts reach the
DPM, but selecting Boot does not yet start a VAX boot sequence.

For reset and lock checks, use the optional manual AA program as a visible
nonzero marker:

1. Set Local, service-reset, then choose **Load register writes** and load
   `games/VAX750/Diagnostics/CPU/literal-aaaaaaaa.RDM`.
2. The console should say **FILE LOADED**, and show captured **WH AAAAAAAA**.
3. With key Local, **Panel Reset** should clear WH to `00000000`.
   Reset returns to the RDM console; load `Inspect/wh-byte-0.RDM` to select
   the bus monitor again without changing the cleared capture.
4. Reload the AA file from Local after service Reset. Change to Secure and
   select Panel Reset. WH should remain `AAAAAAAA`.
5. Still in Secure, **Core Reset (service)** should clear WH. It is the
   maintenance reset and remains available while the virtual panel is locked.
6. Repeat with Remote and Remote-Secure: REMOTE should illuminate, Remote
   permits Panel Reset and Remote-Secure locks it.
7. Off extinguishes POWER and holds the guest CPU reset. The panel, console
   and MiSTer OSD stay visible. Return to Local/A/Halt and service-reset.

Remote transport and TU58 activity are not implemented. The on-screen
switches and lamps do not require a physical panel accessory.

## Optional manual files

Each CPU file can still be loaded through **Load register writes**. Set Local
and service-reset before a new CPU program. Read the full captured WH value
in hexadecimal directly on the console:

| File | Expected WH |
| --- | --- |
| `literal-aaaaaaaa.RDM` | `AAAAAAAA` |
| `literal-55555555.RDM` | `55555555` |
| `literal-33333333.RDM` | `33333333` |
| `literal-0f0f0f0f.RDM` | `0F0F0F0F` |
| `literal-00ff00ff.RDM` | `00FF00FF` |
| `literal-0000ffff.RDM` | `0000FFFF` |

The Inspect folder selects individual original RDM readback registers. The
console's HOST/READ fields show their address/value in hex. WH byte 0 is at
F830 and byte 3 at F833. `clock-status.RDM` requires bit 7 set;
`execute-pointer.RDM` should read `C4`: pointer `04` in bits 5–0 and clock
controls `11` in bits 7–6. Trace-low/high should read `03`/`18`.
Perform inspection loads without resetting if you want to keep the capture.
Loading a file clears any previous automatic-test PASS indication, because
that result does not certify the newly loaded program.

## Record results and build scope

Fill in `TEST-RESULTS.md`. For a failure include a photo of the entire screen,
MiSTer software version, video connection, key/action settings and the exact
sequence leading to the failure. If the display is absent, note whether F12
still works and whether other cores display normally using the same settings.

The RBF is copied unchanged from the linked successful CI build. Internal
timing and clock/loop checks must pass before packaging. Original ROM IN.INIT
and all 124 comparisons in 06B run in CI, alongside forty other FPGA passes;
SPA 024 remains a recorded baseline failure. These full adaptive tests are CI
evidence, not on-board menu options. External board I/O timing coverage and
physical hardware validation remain open.

Source, timing and comparison evidence are in `evidence/`. `manifest.json`
records the image and its checksums. To verify the extracted files use
`sha256sum -c CHECKSUMS.sha256` on Linux or
`shasum -a 256 -c CHECKSUMS.sha256` on macOS.
