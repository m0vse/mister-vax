# MiSTer diagnostic synthesis and fitting

The target is the DE10-Nano's **5CSEBA6U23I7**, using the complete standard
MiSTer `sys_top` framework. The wrapper connects the actual KA750 DPM, MIC
and CCS models to the existing functional RDM register interface. It includes
the unchanged physical 6144-word ROM dump. This is a bring-up experiment,
not a bootable VAX or a complete 11/750 implementation.

The [Quartus workflow](../.github/workflows/mister-fit.yml) runs synthesis,
fitting, assembly and timing analysis. Its `mister-quartus-fit` artifact
contains compiler logs, complete reports, input provenance and any generated
programming files. A failed synthesis is not a fit measurement. A successful
fit or generated RBF alone is not evidence of timing closure or CPU correctness.

## Current internal timing result

[Run 51087127380](https://github.com/m0vse/mister-vax/actions/runs/51087127380),
commit `7f6ff6c`, passes the strict fit/timing gate with the sampled-state build.
The native workflow, fit/timing job, diagnostic job and cross-job provenance
gate all passed. ROM IN.INIT and all 124 original 06B comparisons passed;
forty other sampled-state diagnostics passed. SPA 024 remains the same
recorded baseline failure, rather than being counted as a pass.

Original hardware connectivity and the FPGA latency changes are documented in
[the clock adaptation evidence](fpga-state-timing.md).

| Check | Routed result |
| --- | --- |
| Setup | +0.453 ns |
| Hold | +0.192 ns |
| Recovery | +3.836 ns |
| Removal | +0.820 ns |
| Unconstrained clocks | 0 |
| Combinational loops, including small-loop warnings | 0 |
| ALMs | 16,904 / 41,910 (40%) |
| Block-memory bits | 950,064 / 5,662,720 (17%) |
| RAM blocks | 165 / 553 (30%) |

The complete MiSTer framework is included: DSP usage is 33 / 112 (29%) and
PLL usage is 3 / 6 (50%). The external SDRAM module is not needed for this
configuration's capacity. An RBF is available in the run's `mister-quartus-fit`
artifact.

**Internal timing passes; full board-level closure remains incomplete.** The
standard framework still reports 14 unconstrained input and 84 output paths,
so `timing_closed` correctly remains false. No I/O delays were invented to
clear that field. The image has not been tested on physical MiSTer hardware
and does not boot a VAX operating system.

## Reproducing the build

Python 3 and stable Icarus Verilog 13.0 are needed for preparation and the
sampled-state regressions; CI pins the exact simulator release commit.
Quartus Prime Lite 17.0.2 with Cyclone V support runs in Linux;
the workflow uses an immutable Docker image digest. The framework commit,
archive hash, FPGA part and compiler image are in
[`fpga/mister/framework.json`](../fpga/mister/framework.json).

```sh
python3 scripts/inspect_rom.py --fetch
python3 scripts/build_mister.py --fetch --prepare-only --clocked-memory --clocked-state
python3 scripts/check_mister.py
# In Linux with Quartus installed:
cd build/mister
quartus_sh --flow compile vax750
quartus_sta -t timing.tcl
cd ../..
python3 scripts/build_mister.py --summarize-only
```

Preparation replaces `build/mister`. The simulation preparation directory is
copied into this independent project before FPGA-specific transformations.
Quartus reads `build/mister/vax750.qpf`. The original submodules are unchanged.

## Wrapper behavior and scope

The core starts halted, with a power-on reset and an OSD reset action. The
CPU oscillator is initially **1.5625 MHz** (25 MHz divided by 16), to allow
conservative physical bring-up. This is not a claim about the original CPU's
clock frequency or achieved performance.

The status screen shows live control-store address, WBUS, MBUS, CMI data and
host readback in successive rows. Bits run from most significant on the left.
Set bits are green; red indicates a latched control-store parity error.
These are observations, not an on-screen diagnostic pass indication.
The display uses a two-register asynchronous observer. Running buses can
briefly show mixed values; stopped buses settle through both registers.
Only its first observation register has a timing exception. CPU, RDM and
memory paths are not covered by that exception.

The OSD can load an `.RDM` file consisting of repeating three-byte records:
address low byte, address high byte, register write data. Downloads apply
backpressure between register writes so FETCH/STEP operations can settle.
The interface implements the existing diagnostic register subset, not an
8085 or the physical RDM board. The local open-collector CMI drivers feed
back into their inputs, with the external bus released. There is no CMI
memory slave, full UBI/PCS, console firmware execution, TU58 controller,
disk controller or OS boot path.

The wrapper regression loads six original ECKAB 008 literal programs into
the actual diagnostic store. It checks 54 register/stop results through the
same connected DPM/MIC/CCS boundary used for synthesis. The existing original
diagnostics and hardware fault/removal regressions remain separate CI checks.
The artifact also includes six `literal-*.RDM` smoke programs generated from
the same register writes. After loading one, the low byte of the host-readback
row should match the filename's low byte. This is a manual bring-up aid;
the display does not certify that a diagnostic passed.

## FPGA memories

CI selects `--clocked-memory`. This threads the 25 MHz clock through the
storage hierarchy, samples SRAM writes while their enables are active and
registers reads by one fast-clock cycle. SRAM samples on the falling
fast-clock edge, opposite the divider's CPU transitions, to avoid the
coincident-edge hold failure measured in the first fit. ROM samples on the
rising edge: its host-clocked reset/address controls need a full fast-clock
period, as shown by the second fit. The physical ROM contents are
unchanged and mapped into M10K blocks. Chip select, output disable and
inversion remain explicit. Unwritten SRAM remains unknown in simulation.

The fast clock is sixteen times the CPU oscillator. Address/data/enables
must settle across a fast-clock edge, and data must reach its consumer
before the next CPU edge. This is a latency adaptation, not an electrical
equivalence claim. `scripts/check_fpga_memories.py` executes the unchanged
ROM initialization and all 124 original 06B comparisons against these exact
generated memory models. Status polling advances actual oscillator time;
host software never supplies expected data or a synthetic STOP.

Omitting `--clocked-memory` retains the level-sensitive SRAM models for
comparison. The native scratchpad's simulation-only zero initialization is
removed in both FPGA configurations: physical 74S189 power-up data is not
guaranteed. The pinned upstream simulation sources are preserved.

## Repairs exposed by Quartus

* The source files require SystemVerilog macro token pasting. Quartus 17
  additionally needs the nested scratchpad-bank calls expanded into their
  identical byte calls.
* Diagnostic-store pointer access uses an explicit module port.
* FPGA skew-register reset blocks use an explicit asynchronous assertion
  edge. This changes their response to reset release from the simulation
  source; no capture is required on release. This is an FPGA adaptation.
* CAK invalidation-write state had two identical procedural drivers. The
  reconstructed sequencer now owns the single flip-flop.
* UTR micro-vector outputs drove the entire four-bit port twice. The repair
  follows [DC628 pp.396–397](https://pbx.sh/files/comet/EK-GA750-RM-001/EK-GA750-RM-001-UTR-DC628.pdf):
  independent upper-pin enables, the additional DO SRVC L qualification on
  bit2, and the separate low two pins. All 512 data/enable combinations
  pass; removing the repair fails the regression.
* The SAC IRD counter's two-clock process was unsynthesizable and lacked
  its direct initialization clear. The replacement follows
  [DC617 p.296 and Table7 p.298](https://pbx.sh/files/comet/EK-GA750-RM-001/EK-GA750-RM-001-SAC-DC617.pdf):
  an M-clocked internal register and separate IRD1 output override. The
  regression checks 256 control combinations and 2560 transitions.

The MIC CMI resolver also needed its MDP connection restored and its lower
25-bit released mask corrected. The September 1980 prints, MIC01/MIC02
(data routing) and MIC07 (CMK), show all 32 data-path pins and the additional
CMK drivers on 31:25. A 4096-case regression checks the resolved bus and its
released state.

The experimental STATUS VALID request-spacing guard remains enabled. The
ROM-backed 06B now passes without the three ADD REG ENA STATUS VALID
qualifiers with the corrected PRK address and prefetch retirement logic.
The FPGA still includes the address-enable qualifiers pending full boot and
native diagnostic verification.
Original gate-array timing, latch behavior in the FPGA and unconstrained
paths still require review before any hardware success claim.

## First measured fit

The first complete fitted build used a 50 MHz core PLL and the original
positive-edge memory adaptation. [CI run 51034503268](https://github.com/m0vse/mister-vax/actions/runs/51034503268)
completed compilation and the ROM/06B FPGA-memory regression successfully:

| Resource | Used | Device capacity |
| --- | ---: | ---: |
| ALMs | 15,235 (36%) | 41,910 |
| Registers | 17,716 | — |
| Memory bits | 949,505 (17%) | 5,662,720 |
| M10K blocks | 156 (28%) | 553 |
| DSP blocks | 33 (29%) | 112 |
| PLLs | 3 (50%) | 6 |

This includes the standard MiSTer infrastructure, not just an isolated CPU.
It generated a 2.8 MiB RBF. The result establishes capacity for this partial
system; missing UBI/PCS/peripherals are not included.

That first build was not timing closed: setup slack was −8.214 ns, hold slack
was −1.083 ns, eleven derived/control clocks were unconstrained, and the
bus/latch network produced 1528-node and 3159-node combinational loops. The
25 MHz/negative-edge revision targets the measured display setup and SRAM
hold paths. Full clock/latch timing coverage remains a separate requirement;
the build summary never equates successful fitting with timing closure.

## Front panel

The default video view now includes an [11/750 front panel](front-panel.md), with OSD switches connected to the DPM and an optional bus monitor. The indexed artwork uses an additional synchronous ROM; capacity figures from earlier fits exclude it. RUN remains explicitly unavailable until console state is implemented.

## Measured 25 MHz baseline

[Run 51041726861](https://github.com/m0vse/mister-vax/actions/runs/51041726861), commit `16c875e`, completed fitting and the FPGA-memory ROM/06B regression successfully before the panel artwork was added. It used 15,186 ALMs (36%), 949,650 memory bits (17%), 158 RAM blocks (29%) and 33 DSP blocks (29%). The split rising-edge ROM/falling-edge SRAM revision achieved analyzed setup **+0.096 ns**, hold **+0.248 ns**, recovery **+3.912 ns** and removal **+0.931 ns**. This improves the measured paths without treating CPU paths as false paths. Ten internal clocks remain unconstrained and the source bus/latch network still produces combinational loops, so this is not full timing closure. Later panel builds must be measured separately.

## First measured panel build

[Run 51045511777](https://github.com/m0vse/mister-vax/actions/runs/51045511777), commit `354815f`, completed full fitting, assembly, panel/wrapper regressions, original ROM initialization and all 124 FPGA-memory 06B comparisons. It generated an RBF with **17,522 ALMs (42%)**, **949,840 memory bits (17%)**, **161 RAM blocks (29%)** and **33 DSP blocks (29%)**. Quartus optimized the artwork substantially, so raw pixel-array size does not predict final memory use.

The new raw key/reset decoding introduced a measured **−2.411 ns setup** path from HPS `status[8]` through CPU reset into MIC TLB RAM data; hold remained **+0.232 ns**. The subsequent wrapper registers reset selection at 25 MHz to remove that decode from the half-cycle memory path. Board reset and PLL loss retain asynchronous assertion. This is a wrapper timing adaptation, not a change to the original panel switch encodings or a timing exception. Hexadecimal initialization also produced per-word padding warnings; exact-width binary data and explicit address-depth padding replace it. The registered-reset revision must be assessed from its own fit report.

## Registered-reset panel measurement

[Run 51049497243](https://github.com/m0vse/mister-vax/actions/runs/51049497243), commit `24daf91`, successfully fitted and assembled the registered-reset panel image. It uses **17,667 ALMs (42%)**, **949,840 memory bits (17%)**, **161 RAM blocks (29%)**, **33 DSP blocks (29%)** and **3 PLLs (50%)**, including the standard MiSTer framework. The exact-width ROM removes the artwork padding/truncation warnings, and the panel reset path now has positive setup slack.

The worst remaining analyzed path is RDM `rdctrl[6]` to MIC TLB RAM data, with **−0.059 ns setup**. Hold is **+0.206 ns**, recovery **+3.769 ns**, and removal **+0.624 ns**. Eleven clocks and 14 input/84 output paths remain unconstrained; the source network reports 1532-node and 3227-node combinational loops. The generated RBF therefore establishes capacity and provides an experimental diagnostic image, **not timing closure or a hardware-tested boot image**. The report records `timing_closed: false` rather than masking the remaining failure with an exception.

## Sampled-state timing work

CI now tests an opt-in [sampled-state FPGA adaptation](fpga-state-timing.md), which replaces data-dependent FPGA clock pins with fast-clock event enables. Its own fit reports are required; the measurements above describe the earlier native-clock builds.

## Readable-console / one-action test image

Experimental revision `13acd0f` keeps the panel artwork at the top and adds a
readable hexadecimal console beneath it. F12 **Run CPU smoke tests** executes
the original six programs and all 54 comparisons in FPGA logic. Expected data
is used only by the comparator. The CI test also injects a broken readback,
requires FAIL and checks that reset clears the result.

[Fit run 51117900729](https://github.com/m0vse/mister-vax/actions/runs/51117900729)
passes setup **+0.663 ns**, hold **+0.188 ns**, recovery **+3.401 ns**, removal
**+1.098 ns**, with zero unconstrained clocks and zero loops. Usage is 17,633
ALMs (42%), 958,256 memory bits (17%), 166 RAM blocks (30%) and 33 DSPs (29%).
External I/O coverage and physical hardware validation remain open.

## Original ROM console fit

Revision `4d3d452` adds functional CON/TOK register interfaces, maintenance
entry to the unchanged ROM console, a keyboard FIFO and scrolling terminal.
[Quartus job evidence](https://github.com/m0vse/mister-vax/actions/runs/51151923594)
reports:

| Resource/check | Result |
| --- | --- |
| ALMs | 20,744 / 41,910 (49%) |
| Registers | 25,033 |
| Block-memory bits | 966,896 / 5,662,720 (17%) |
| RAM blocks | 168 / 553 (30%) |
| DSP blocks | 33 / 112 (29%) |
| Worst setup slack | +0.529 ns |
| Worst hold slack | +0.181 ns |
| Worst recovery slack | +4.021 ns |
| Worst removal slack | +0.999 ns |
| Unconstrained clocks / combinational loops | 0 / 0 |

The actual sampled emu simulation executes the ROM initialization and parser,
accepts PS/2 deposit/examine commands for R0 and R1, checks that Secure rejects
input and Local restores it, and captures the [combined console screen](images/rom-console-screen.png).
No ROM word is patched. This is a maintenance entry, not full cold boot.
See [ROM console bring-up](rom-console.md).

Internal analyzed timing passes; the existing 14 unconstrained input and 84
output paths still prevent a complete board-level timing-closure claim.
The earlier diagnostic image has a [user hardware report](hardware-validation.md);
physical validation of this new console image is separate.

## RAM-program build: HDMI maximum timing path

The first START/CONTINUE fit (`8c30f41`, run51199942336) fitted at 49% ALMs
and passed both native and sampled CPU regressions. Its setup failure was
in the standard framework's HDMI adaptive scaler, from `o_h_lum_pix.r` to
`o_poly_lum`: −0.155 ns at 148.5 MHz. The VAX sampled-state clock had
+8.056 ns setup slack. There were no unconstrained clocks or combinational
loops. That image is not a verified timing pass.

`scripts/framework_video.py` applies a reproducible adaptation to the pinned
MiSTer `sys/ascal.vhd`: compute all three channel comparisons in parallel and
select their maximum with mutually exclusive masks. The previous function
selected max(R,G) before comparing that muxed result with B. Register stages,
pixel values, clocks and timing constraints remain unchanged.

`scripts/check_framework_video.py` extracts the actual original function from
the hash-verified framework archive and the prepared VHDL function. GHDL
compares both with the mathematical maximum for every one of the 16,777,216
RGB input values. CI runs this before the new fit. The function hashes and
prepared VHDL file hash are included in build provenance. Fit and timing results
must still pass independently; functional equivalence alone is not closure.

The later UBI fit (147af77) failed setup in the HDMI output sweep at
−0.356 ns from `o_hcpt` to `o_vcpt_pre3`. The sweep adaptation registers
the saturated total-minus-one limits when the existing mode parameters
are sampled. The count comparison then uses the registered limit directly.
The GHDL check exercises every 12-bit count/total pair, including zero.

The combined 462f5f5 image met timing (+0.390 ns setup, +0.264 ns hold;
zero unconstrained clocks). Fitting used 26,603 ALMs (63%). The MAP
register block accounted for 5,423 logic cells and 9,805 registers in
analysis because the byte-slice write pattern prevented RAM inference.
The next revision uses a synchronous 512×19 memory and a read-modify-write
cycle for partial writes. All 512 entries and all four writable byte lanes
are exercised by the CMI regression, including persistence across I/O init.
Quartus inferred an `altsyncram` for the map in 231c8c5. The fit used 21,259
ALMs (51%), recovering 5,344 ALMs, and 231 M10Ks (one additional block).
Setup slack was +0.520 ns and hold slack was +0.190 ns.
