# MiSTer VAX-11/750 front panel

The default video view recreates the 11/750 panel in original pixel art, based on the physical panel supplied by the project owner. This preview is captured from the actual synthesizable video RTL by Icarus, rather than drawn by a separate UI mock-up.

![Simulated 11/750 panel](images/front-panel.png)

The panel remains at the top of the screen, with a readable diagnostic console
below it. Open F12 to select **Run CPU smoke tests**: the menu closes and the
console shows the real comparison progress and PASS/FAIL result. All eight
hexadecimal WH digits are visible, alongside CS, clock state, WBUS, MBUS, CMI
and host register readback. There is no longer a choice between seeing the
panel and seeing the CPU status.

F12 also selects boot device, power-on action and key position, **Panel Reset**
and **Core Reset (service)**. Downloadable `.RDM` files remain available for
manual inspection; loading one clears any preceding automatic-test result.

![Combined panel and diagnostic console](images/console-screen.png)

The switches drive the existing DPM hardware inputs; they do not implement a boot device or console in software. The key's Off position holds the guest CPU in reset without switching off the DE10-Nano or MiSTer Linux. Secure positions inhibit Panel Reset. Remote positions select the corresponding key contacts and illuminate REMOTE; remote diagnostic transport is not implemented.

## Hardware references

- [April 1985 KA750 maintenance prints](https://pbx.sh/files/comet/MP01024_KA750_Field_Maintenance_Print_Set_Apr85a.pdf#page=278), sheet **D-CS-5413795-0-1**: boot/action contacts, key contacts, E1 XOR gates and reset pushbutton. E1 pin8 is the first XOR output; it feeds a second XOR with pin13 pulled high. J1-5 `FRONT PANEL LOCK H` comes from pin11 and is low in Local/Remote, high in Secure/Remote-Secure. The earlier model incorrectly used pin8; real console input exposed that polarity error. Panel Reset passes the low LOCK level through SW4 to PB INIT L.
- Pinned upstream `comet-microcode/DEFIN.MIC`, notes 10/11: exact boot and action pin encodings. `INIT.MIC` consumes them through FPS1/FPS2.
- Original **DPM15–17**, implemented by upstream `but.v`: FPS1 (`34`) reads `{CON HALT L, FP START[1:0]}`, FPS2 (`33`) reads `{0, FP BOOT[1:0]}`, FPS3 (`32`) reads `{0, SYNCHR ACLO H, FRONT PANEL LOCK H}`.
- [VAX hardware handbook](https://www.vaxhaven.com/images/9/9c/EK-VAXV3-HB-001.pdf#page=114), printed pages 102–104: panel operation and lamp meanings. RUN indicates console program mode, rather than simply a running CPU clock.

| Selection | Raw hardware encoding |
| --- | --- |
| Boot A / B / C / D | FP BOOT = `11` / `10` / `01` / `00` |
| Halt / Boot / Restart-Boot / Restart-Halt | FP START = `11` / `10` / `00` / `01` |
| Local / Secure / Remote / Remote-Secure | LRD[1:0] = `10` / `11` / `01` / `00` |

## Implemented scope

POWER reflects virtual power with the FPGA PLL locked. ERROR displays the existing diagnostic parity latch; the original dim/bright control-store/double-error behavior is not yet reproduced. Reset drives the existing integration reset boundary while its unlocked pushbutton is held, with one 25 MHz host-clock cycle of registered selection latency; exact PCS/UBI reset distribution is not yet implemented. The action selector reaches the DPM but does not cause a complete power-up boot in the current incomplete system.

RUN is gray while console state is unavailable. With the [original ROM console](rom-console.md) active, the CON HALT state supplies the known program-mode lamp state; this is separate from whether CPU microclocks are running. TU58 activity and remote FAULT/TEST/CARRIER stay inactive until those devices exist. RDM register-file downloading is not represented as tape activity.

## Implementation and validation

`panel_controls.sv` encodes the switches. `panel_video.sv` renders a two-clock synchronous 640×128 indexed ROM; `scripts/front_panel_art.py` generates its pixels with no external fonts or photographed image data. The artwork's SHA-256 is recorded in the build manifest. Both panel and bus views share aligned sync and blanking pipelines. Exact-width binary ROM words avoid hexadecimal padding/truncation warnings. The visible art contains 737,280 bits, with zero padding to the 17-bit ROM address depth; inspect each Quartus report for actual resource use.

`python scripts/check_mister.py` runs the existing CPU integration checks plus:

- 512 combinations of switches, virtual power and Reset, including invalid key settings that default to Off.
- The actual DPM FPS1/FPS2/FPS3 multiplexer RTL, connected to the panel encoder.
- Video-ROM latency, live/unknown/off lamps and switch highlighting, with an RTL-generated PNG in `reports/mister/front-panel.png`.
- The complete `emu` wrapper: OSD settings reach the actual DPM pins, secure positions inhibit Panel Reset, service Reset remains available, and Off holds the guest in reset. Only HPS/PLL inputs are stubbed for this integration test.

These checks run before every MiSTer Quartus fit in CI, and the preview is included in the fit artifact. Original ROM initialization and diagnostic 06B run in the parallel diagnostic job. The [current sampled-state fit](mister-fit.md#current-internal-timing-result) uses 40% of ALMs and 17% of memory bits, with positive analyzed timing, zero unconstrained clocks and zero combinational loops. External I/O timing and physical hardware validation remain open.

## Trying a fitted diagnostic image

Download the `mister-quartus-fit` artifact from a successful [MiSTer workflow run](https://github.com/m0vse/mister-vax/actions/workflows/mister-fit.yml). Review `result.json` for that revision's resource and timing results. Copy its `vax750.rbf` to the MiSTer SD card's `_Computer` directory and select it from MiSTer. The archive also contains `front-panel.png`, build provenance, and the six `literal-*.RDM` programs.

The [test-image package](mister-package.md) collects these files with all-byte readback selectors, a bit-display reference, reset/key checks and a results checklist. Its files are replayed through the actual `emu` downloader and panel logic in the packaging workflow.

The first visual checks are a lit POWER lamp, gray RUN, boot A, action Halt,
and key Local. Choose **Run CPU smoke tests** in F12 and expect PASS with 54/54
comparisons. WH should finish at `0000FFFF`. OSD switches move their existing
panel highlights. Off extinguishes POWER and holds the guest reset while the
panel and console remain visible. The packaged guide gives the reset/lock
checks and optional manual-program expectations.

The one-action engine uses the original six long-literal microprograms and
54 register comparisons shared with the existing wrapper regression. Expected
values are comparator inputs only; actual RDM readbacks determine the result.
A broken-readback injection must report FAIL. Service Reset cancels a running
test and clears its result. This is a CPU datapath smoke test. The separate
**Start VAX ROM console** action now enters the real console microcode through
a maintenance bootstrap; complete cold boot and CPU/system self-test remain
unimplemented.
