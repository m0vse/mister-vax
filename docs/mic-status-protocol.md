# MIC status handoff and request spacing

The CMK status path now has a phase-checked master/slave implementation of
its documented flip-flop and lookahead output. Three related phase/reset
errors have been corrected. **Request spacing remains unresolved against
original silicon:** the added STATUS VALID qualification is still needed
by this reconstructed model, and is still marked experimental. Removing it
continues to fail the fourth original 06B comparison, XB1, after three passes.

## What the documents establish

The [gate-array reference](https://bitsavers.trailing-edge.com/pdf/dec/vax/750/EK-GA750-RM-001_VAX-11_750_Gate_Array_Chip_Reference_Manual_1981.pdf)
and [MIC schematics](https://pbx.sh/files/comet/MP01024_KA750_Field_Maintenance_Print_Set_Apr85a.pdf)
were inspected as rendered pages, including signal polarities and clock pins.

| Component | Printed specification | Implementation and regression |
| --- | --- | --- |
| CMK/DC623 | pp.124-128: STATUS VALID L is low when status Q is set or B CLK H and status D are true; Q samples D on rising B CLK L | A low-phase master and high-phase slave implement the rising-edge FF. Output is `~(master | slave)`. All 64 rows of the independently factored D equation, both clock phases, and 128 handoffs are checked with actual ADK/CAK/UTR receivers. PRK's distinct retirement delay is also checked. |
| ADK/DC626 | **p.32**: CYC IN PROG RS state is set by ADD REG ENA H and reset by STATUS VAL H **or PROC INIT H** | Add the missing processor-initialize reset. The earlier report incorrectly said the state definition was unavailable; it is explicit on this page. This inference flag has been removed. |
| ADD/DC609 | pp.18-20: MA retains the preceding falling-edge data when LATCH MA is sampled low at the next rise, and reopens when it is sampled high | Correct the MA transparency gate to the high clock phase. A dedicated bench checks low-phase hold, high-phase update, capture, continued hold and reopening. |
| UTR/DC628 | p.387: ADD REG ENA DEL alone samples falling B CLK L and asynchronously clears when address enable is inactive | Replace its use of the broken upstream `FF_RESET_N` macro, which actually uses `posedge`, with an explicit falling-edge process. The correction is scoped to this documented UTR state. |

MIC03 and MIC06-07 (print-set PDF pp.65,68-69) establish the ADD/ADK/PRK/CMK/UTR
clock, address-enable and status wiring. They do not expose the gate arrays'
internal propagation paths. No arbitrary clock skew, fixed propagation delay,
changed JK priority, forced baseline completion or extra host clock pulse has
been installed to make the diagnostic pass.

## Board revision matters: CMK versus CML

The [earlier print set](https://pbx.sh/files/comet/MP01024_KA750_Sep80_Schematics.pdf#page=51)
shows **DC623/CMK at E103** on MIC07. The April 1985 MIC07 sheet instead
shows **DC651/CML** at that location. The 1981 CPU Technical Description,
Figure 2-69 (PDF p.212), also identifies DC623/CMK.

This is a real variant, not an alternate spelling. DEC's
[K-RM-1175X Rev A revision-control document](https://pbx.sh/files/comet/1175xrva.txt),
sections 1.2 and 5.2, identifies DC651 at E103 for the later kernel; section
6.5's DR750 revision summary requires CML part 19-14725-00 to replace the
installed controller. The January 1983 Magic Book, printed p.45 (PDF p.47),
describes CMK/CML service checks but supplies no replacement internal status
or address-enable equations. The revision document also lists a STALL glitch
correction under L0003-TW006; it does not supply a CMK/CML gate timing model.

The current RTL explicitly instantiates **dc623_cmk**. Its functional status
validation is against DC623's reference and the earlier wiring, not a claim
to have recovered DC651/CML. Pin compatibility alone cannot establish matching
internal propagation order. This distinction is retained in the profile and
06B execution report. CML support needs its own verified source or hardware
evidence; the added guard must not be relabeled as a CML implementation.

## CMK phase equivalence

Let D be the printed status equation, Q its registered state, and C be B CLK L.
The printed output is `~((~C & D) | Q)`. The implementation uses the master
of that same rising-edge flip-flop for lookahead, rather than adding an
independent delay latch alongside an edge-triggered model.

| Settled clock phase | Master | Slave Q | Active-low output |
| --- | --- | --- | --- |
| Low | Current D | Previous sampled D | `~(D | Q)` |
| High | D captured at the rising edge | Same captured D | `~Q` |

These are the printed equation's two phase cases. D changes during the high
phase cannot affect the output. At a 0-to-1 completion handoff, the master
already holds one before the slave becomes one, so there is no artificial
inactive pulse between a zero-delay clock inverter and a nonblocking FF update.
The regression checks the real asynchronous-clear receivers, rather than only
sampling the CMK output after such a pulse has disappeared.

This establishes a functional realization for known clock phases and settled
inputs. It does **not** recover the ASIC's internal gates, setup/hold limits,
clock skew or analog propagation delays. The rest of this project likewise
uses functional RTL; no gate-level equivalence to a physical 11/750 is claimed.

## Why the request guard remains

ADK pp.30/35, CMK p.126 and PRK p.276 do **not** contain our additional
STATUS VALID qualification on the address-enable J input. The source therefore
cannot justify presenting that interlock as original DEC logic.

A fresh 06B run with only that qualification removed still produces:

1. A valid first cache/XB0 comparison and the original address checks.
2. A new CMK address-enable at an edge whose preceding STATUS VALID is
   still active. The PRK's status-retirement state lasts longer than the
   ADK's asynchronously cleared status state.
3. The fourth comparison fails: expected XB1 `55555555`, received `AAAAAAAA`.

The source-checked ADD phase, UTR edge and ADK reset corrections do not remove
this counterexample. The phase-equivalent CMK implementation does not remove
it either. Trying a blocking-assignment status FF also left the same failure;
that scheduling change is not part of the implementation.

CI now retains a **read-only CSV protocol trace** for the baseline and each
negative run. The baseline must have no observed request launch across an old
completion. Guard removal must contain an explicit before/after overlap
witness and fail exactly the fourth original comparison after three passes.
An unknown, timeout, unrelated comparison failure or changed counterexample
cannot satisfy this regression. This is a regression for a known limitation,
not a claim that guard removal creates a defect in original hardware.

Resolving the remaining difference requires additional evidence: a gate-array
logic/timing drawing, a documented hardware ECO affecting this sequence, or
original-hardware traces correlated to the diagnostic's first prefetch pair.
Useful capture signals are B CLK L, STATUS VALID L, ADD REG ENA L, PREFETCH L,
XB SELECT, CLK SEL, MAD/PAD and the relevant microaddress. The reviewed pin-level
prints and functional equations do not establish the missing propagation order.
The guard remains visible in the profile and `request_spacing_resolved` remains
false in the execution report.

## Reproduction and CI

```sh
python3 scripts/run_mic_protocol_regression.py
python3 scripts/run_prefetch_diagnostic.py
python3 -m unittest discover -s tests -v
```

Each of the four component benches must pass the corrected implementation and
fail when its correction alone is removed. The dedicated elaboration job runs
these checks and uploads `reports/ka750/mic-protocol/`, including compilation
and execution logs for both versions. The unit suite repeats this contract.

The full 06B runner retains its 31 address patterns, 124 original comparisons,
5,688 original microinstructions, three real-path injected faults and the
request-guard counterexample. `reports/diagnostics/prefetch/` now also contains
`protocol.csv`, per-fault protocol CSVs and a decoded overlap witness in JSON.
No baseline SRAM or expected diagnostic value is supplied by the observer.

## Address latch at PA request completion

The ROM console sequence below runs MTPR R7,TBIS followed by HALT.
The second HALT at the invalidated address makes an erroneous change
of control flow observable without relying on uninitialised RAM.

```text
D/P 2000 003A57DA
D/P 6000 0
D/G 7 6000
D/G E 1F000
S 2000
```

The old sampled design and physical 18829f3 both stopped at 6001.
The CPU should halt at 2004. In the RTL, microaddress 0E94 sources VA
and writes TB. Phase one leaves LATCH MA clear. At the final falling
B CLK L both J and K asserted, acquiring a hold on 6000. At 0E78 the
address multiplexer selected PC correctly, but the held output fed
6000 back to PC instead of 2003.

[DC624 pp.279–280](https://pbx.sh/files/comet/EK-GA750-RM-001/EK-GA750-RM-001-PRK-DC624.pdf)
describes the J/K logic and M-clock release.
[DC609 p.20](https://pbx.sh/files/comet/EK-GA750-RM-001/EK-GA750-RM-001-ADD-DC609.pdf)
describes when the MA latch reopens. The sampled model qualifies
the PA acquisition term with M CLK ENABLE low. This is a timing
adaptation inferred from the trace. The printed J equation does
not show that extra qualification. MEM REQ and UTRAP remain independent.
The PRK unit test checks acquire, release and trap priority. The ROM
console test checks the resulting instruction stream.

### IRD fetch across a cold system page

The ROM console regression places a BISL3 opcode at 800251FF and its
immediate specifier on the following page. Warming the second translation
before the jump masked two faults. DC624 pp.273 and 283 require both
buffers for this two-byte request. When SAC restores IR on a microtrap,
the live LD OSR decode can drop before DC628 samples LATCHED UTRAP on
rising B CLK L (p.387). The FPGA holds the prior half-cycle's operand
request during phase-two IRD. This register models the timing of the
handoff and is an implementation choice.

DC628 p.398 qualifies GEN DEST INH with service or an actual trap of
priority 1 through UNALIGNED DATA WRITE UNLOCK. The live
encoder can return to zero while LATCHED UTRAP still holds a vector.
Interpreting zero as a high priority caused UBI15 E28 to record a false
inhibit on an execution-buffer miss and DPM16 E46 to repeat 15FC.
Treating zero as unconditionally idle lost the inhibit on a pending
data access. The sampled implementation captures the inhibit decision
with the selected vector and uses that decision until the trap releases.
The [VMS queue probe](rh750-boot.md) checks the data case.
The corrected path takes vector 0029, then 15FD, refills the translation,
and halts at 80025208 with R0=00001BE1 and R1=B0001BE1.
