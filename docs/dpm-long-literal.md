# Long Literal Register to WBUS Data Path

`python3 scripts/run_long_literal_diagnostic.py` executes original TU58 ECKAB
V09.01 **test 007** against the actual `ka750_dpm` RTL. It completes 14 monitor
pseudo-instructions, executes the four original DCS micro-words, and passes
both tape comparisons:

- The captured stop address is **1803 hex**.
- The RDM WH register contains **55555555 hex**, received from the DPM WBUS.

No additional DPM logic correction was needed. The microinstruction trace is
recorded on actual M CLOCK edges, including the four observed addresses and
80-bit words. A unit check compares those words with the original loaded tape
records and verifies that clocks remain halted afterward.

The runner detects 33 faults: each of the 32 WBUS lines stuck opposite its
expected value in the original alternating pattern, plus disabled WH capture.
This is coverage of the original test's single pattern, not both stuck
polarities on every wire. An unrelated simulator error or timeout does not
count as a detected tape-comparison failure.

## Data and control path

The tape supplies these four micro-words, unchanged:

1. NOP, next address 1801.
2. Load the long-literal register with the encoded 55555555 pattern.
3. Read LONLIT through SPA/RBUS and the ALP path onto WBUS, with RDM capture.
4. NOP with the diagnostic control-file STOP bit, next address 1804.

The RDM adapter now implements the required control-file execution subset:
active-low STOP, TRACE and WBUS-to-WH. It latches each CF with its micro-word,
captures the real WBUS at M CLOCK H rising, and requests HALT from the actual
SAC when the latched STOP bit asserts. WH is never filled from an expected
Python value, and BURST does not emulate micro-operations in Python.

The DPM supplies the low NEXT address. The existing external high-NEXT latch
now also provides a functional high-address driver when the DPM releases
DISABLE HI NEXT. This supplies the control-store/RDM board boundary needed
for autonomous four-word execution; a full CCS/PCS board is not instantiated.
The DCS fixture indexes by the resolved CS bus address. FETCH is currently
restricted to word zero, and BURST to this test's stored stop at word three;
nonzero FETCH offsets, general control-file programming and full RDM trace
history remain unsupported.

The host FETCH adapter follows START_EXECUTION: force the DCS base address,
pulse CLEAR CF, step one microstate to load the first word, then release
address inhibit. BURST requests RUN and waits for hardware to stop, with a
bounded polling budget. Clearing the CF afterward uses the saved HALT value
so it cannot accidentally restart the CPU. ENABLE_TRAP records the monitor's
software flag; it does not synthesize a trap or implement missing MIC logic.

## Evidence and limits

The [ECKAB listing](https://bitsavers.trailing-edge.com/pdf/dec/vax/microfiche/750/ECKAB-9.2__11-750_DPM___MICRO_DIAG__EP-ECKAB-DL-9.2__JUN_1987_bw.pdf),
PDF pp.84–85, preserves V09.01 test 007, its micro-words and expected results.
The [ECKAA monitor listing](https://bitsavers.trailing-edge.com/pdf/dec/vax/microfiche/750/ECKAA-8.7__VAX_11-750__UDIAG_MONITOR__EP-ECKAA-DL-8.7__JUL_1986_bw.pdf)
documents START_EXECUTION (pp.108–109), FETCH (pp.176–177), BURST_CLOCK
(pp.191–199), ENABLE_TRAP (p.209), and the CF/register bits (pp.40–41).
The tape binary remains hash-verified before execution.

The [KA750 print set](https://pbx.sh/files/comet/MP01024_KA750_Field_Maintenance_Print_Set_Apr85a.pdf),
DPM12 (PDF p.30), was inspected for the long-literal register bank, LITREG CLK
and LITREG EN connections to active-low RBUS. The existing DPM implements
that register, its CLA clock selection, SPA read selection and ALP datapath.
The observed inverted register value AAAAAAAA corresponds to the logical
55555555 value through the active-low RBUS path.

The RDM/CCS boundary remains a functional adapter, with provisional physical
RDM latch timing rather than a recovered circuit implementation. Full CPU_INIT,
8085 monitor execution, MIC/UBI integration and base CPU ROM execution are not
claimed. An independent adapter test checks CF latch ordering, STOP, capture,
WH byte order/hold and CLEAR CF preserving captured data.

CI runs tests 003–007 and the module regressions. Artifacts are in
`reports/diagnostics/long-literal/`, including the pseudo-instruction trace,
actual microinstruction trace, loaded records, comparisons and fault results.
