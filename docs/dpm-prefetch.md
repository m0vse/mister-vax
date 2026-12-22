# 06B: MIC initialization and instruction prefetch

The hash-verified ECKAB V09.01 **Prefetch Incrementer Test (06B)** now passes
on connected `ka750_dpm` and `ka750_mic`: **31 PC patterns, 124 original
comparisons, 4,034 interpreted instructions and 5,688 executed microinstructions**.
The original 1,248 bursts stop through their stored control-file STOP bits.
Expected cache/XB values come from the unchanged tape comparisons.

```sh
python3 scripts/run_prefetch_diagnostic.py
python3 scripts/run_remaining_diagnostics.py --verify --tests 06B
```

## Initialization boundary

This is a standalone hardware fixture, not an 8085 monitor boot or a complete
CPU_INIT/FETCH_0 implementation. The full verified base ROM is still missing.
The adapter relocates the original ECKAA seven-word LOAD_MEMSCAR/DISABLE_CMI
helper into DCS, then executes a separate TB-invalidation precondition through
actual DPM microinstructions, WBUS and MIC SRAM write controls. Its four-word
loop derives from 06B's CLRTB sequence, substituting ALU NOP and control-file
WD drive so each address comes from the RDM WBUS register. Both address-space
halves are traversed; repeated endpoint operations prime/drain the MA/write
pipeline. The bootstrap executes 1,040 microinstructions, reported separately
from the original diagnostic. No RAM array is seeded by Python or the bench.

A read-only scan requires **512 known invalid TB tags** before the original
test. The unchanged diagnostic then performs its own process-TB and cache
clears. Another scan requires **1,024 invalid cache tags** before prefetch.
Final observers record 124 prefetch requests, 186 XB0 loads, 62 XB1 loads and
1,306 B-clock edges with stall asserted. CMI remains disabled and idle;
there is no external memory responder supplying expected data.

FETCH now accepts the original nonzero DCS starting words 14 and 17 (hex).
The functional RDM adapter selects F801's word during forced-address FETCH
while CSAMR remains 1800, as in the
[ECKAA START_EXECUTION listing](https://bitsavers.trailing-edge.com/pdf/dec/vax/microfiche/750/ECKAA-8.7__VAX_11-750__UDIAG_MONITOR__EP-ECKAA-DL-8.7__JUL_1986_bw.pdf#page=108).
This does not establish complete RDM pin timing. The isolated MIC is primed
from the fetched DPM control word before its real buses/stall/trap outputs
are connected. Normal execution uses those actual outputs.

## Source-checked repairs

All upstream files remain pinned and unchanged. `prepare.py` repairs only
the generated build copy. Original scans were rendered and visually checked.

| Area | Correction | Original evidence |
| --- | --- | --- |
| SMDR decode | E62 is a five-input NOR, rather than NAND of inverted inputs | [Print set](https://pbx.sh/files/comet/MP01024_KA750_Field_Maintenance_Print_Set_Apr85a.pdf#page=66), MIC04, E62 74S260 |
| TB output | Select group1 data rather than parity, AC bits8:5, PTE-valid PAD08 | Same print set, MIC14–17, PDF pp.76–79; MIC16 E18/E39/E60/E80 and E100/E101/E120 |
| MDR routing | Correct enabled/disabled PA mux truth table; cache write bus comes from WDR; XB loads require CLKSEL=10 | [DC607 MDR](https://pbx.sh/files/comet/EK-GA750-RM-001/EK-GA750-RM-001-MDR.pdf), pp.215,218–221, Tables4/6/8; MIC08–16 wiring |
| PRK | Correct crossing sum-of-products, falling-edge PC request, rising-edge XB selection and independent XB1 reset, PREFETCH CYC polarity, MSRC qualifier, LATCH MA OR groups and positive delayed input | [DC624 PRK](https://pbx.sh/files/comet/EK-GA750-RM-001/EK-GA750-RM-001-PRK-DC624.pdf), pp.273–280; MIC06 |
| CAK | Write-allocation K input uses OR, allowing cache read mode | [DC627 CAK](https://pbx.sh/files/comet/EK-GA750-RM-001/EK-GA750-RM-001-CAK-DC627.pdf), p.83; MIC08–11 |

Seven independent chip/board testbenches exercise these repairs, including all
512 TB group/index entries and 1,024 SMDR decode combinations. Each bench
must fail when its corresponding repaired source is replaced by upstream.

## Status handoff and remaining request-spacing adaptation

The follow-up [protocol investigation](mic-status-protocol.md) replaces the
separate lookahead latch/edge-FF combination with a phase-checked master/slave
realization of the documented CMK status flip-flop. It also corrects ADD MA
transparency, UTR delayed address-enable clocking, and ADK processor-initialize
reset. ADK p.32 explicitly defines the previously inferred cycle-state latch.

**Request spacing remains experimental.** The additional STATUS VALID
qualification in `cycseq.vh` is absent from the printed DEC equations. Removing
it still causes XB1 to return AAAAAAAA instead of 55555555. CI records the
actual overlapping request and exact fourth-comparison failure. A silicon
capture or additional gate-array timing/ECO documentation is needed to settle
this remaining difference. A passing functional diagnostic does not establish
ASIC cycle accuracy, ROM boot, synthesis readiness or MiSTer fit.

## CI evidence

The required diagnostic job runs the complete test and four fresh negative
simulations: actual ADD incrementer bit2 stuck low, WDR cache-write bit1 stuck
low, XB0 storage bit0 stuck high, and removal of the request-spacing guard.
Every fault must reach a failed **original known-data comparison**; timeouts,
unknowns and unrelated execution failures do not count as detection.
The catalog job independently enforces the exact committed execution counts
and XB0 fault detection. Required original coverage is now **42/232**, with
**190 blocked/failing** entries still reported honestly.

Artifacts under `reports/diagnostics/prefetch/` retain full original traces,
bootstrap traces, MMIO transactions, SRAM/activity observations and fault
comparisons. CI uploads them as `dpm-diagnostic-execution`.
