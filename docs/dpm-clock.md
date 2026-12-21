# CPU Clock diagnostic against the DPM

`python3 scripts/run_clock_diagnostic.py` runs original TU58 ECKAB V09.01
**test 004, Test CPU Clock**, against a real `ka750_dpm` instance compiled from
the pinned upstream plus the existing preparation overlay. All DPM source
modules and logic IC models are compiled. No DPM clock or sequencer output is
stubbed or forced in the baseline, and no DPM logic correction was necessary.

The tape executes 16 pseudo-instructions and performs all three comparisons:

1. Write F802=60 hex and verify STATUS bit7 says B CLOCK has stopped.
2. Assert DC LOW through F81E, strobe visibility, and check DISABLE HI NEXT H
   (scan position 1C hex) is 1 and MSEQ INIT L (27 hex) is 0.
3. Verify STATUS bit7 says B CLOCK is running, then release DC LOW and END_TEST.

CI also reruns the same tape test with four faults: CLK CTRL stuck at RUN,
CPU oscillator disconnected, DC LOW disconnected, and DISABLE HI NEXT stuck
low. Each must fail at a diagnostic comparison, not merely a simulator error.
The runner keeps hash verification, trace/transaction reporting, bounded
execution and failure on unknown selected values.

## Hardware connections and source checks

The [April 1985 KA750 print set](https://pbx.sh/files/comet/MP01024_KA750_Field_Maintenance_Print_Set_Apr85a.pdf)
was visually checked at these sheets:

- **DPM17, PDF p.35, D-CS-L0002-0-17:** CPU OSC IN H enters E56; SAC E69
  supplies HALT L; E65 gates B CLOCK as NOT(BASE CLOCK H AND HALT L).
  CLK CTRL 00 means HALT and 11 means RUN. These are the existing `clkgen.v`
  and `dc617_sac` paths inside the instantiated DPM.
- **DPM21, PDF p.39, D-CS-L0002-0-21:** E58 DD receives DISABLE HI NEXT H;
  E50 DA receives MSEQ INIT L. Their positions in the monitor's 40-bit scan
  are 28 and 39 decimal. The fixture's visibility capture/shift adapter
  samples the actual DPM output and initialization input at those positions.

The [ECKAB listing](https://bitsavers.trailing-edge.com/pdf/dec/vax/microfiche/750/ECKAB-9.2__11-750_DPM___MICRO_DIAG__EP-ECKAB-DL-9.2__JUN_1987_bw.pdf),
PDF pp.69–70, describes test 004 and its register values/expected bits. Its
source page header is V09.01, matching the tape test. The
[ECKAA monitor listing](https://bitsavers.trailing-edge.com/pdf/dec/vax/microfiche/750/ECKAA-8.7__VAX_11-750__UDIAG_MONITOR__EP-ECKAA-DL-8.7__JUL_1986_bw.pdf),
pp.39–41,98,182–187, supplies register addresses, READ_V_BUS, masked compare
and visibility comparison semantics. READ_V_BUS samples F806 bit0 then pulses
F805 bit7 for each of 40 positions; the host runner follows that sequence.

## Fixture boundaries

The RDM adapter models F802 clock control, F81E DC LOW/visibility load, F805
visibility shifting and F806 clock/serial status. DCSCR bits6:5 are inverted
onto the positive DPM CLK CTRL pins. STATUS bit7 comes from **observed DPM
B CLOCK transitions**, using the independent oscillator as a reference;
it is never computed from the requested mode. A fixed 16-reference-cycle
inactivity timeout substitutes for the unrecovered physical RDM detector
circuit. Each host transaction allows 2000 ns for hardware settling. This
checks behavior, not the RDM's analog timing or 8085 cycle timing.

DC LOW maps to the DPM's MSEQ INIT L boundary; the full UBI power sequencer is
not instantiated. INIT_THE_WORLD pulses that initialization input. The DPM's
external micro-order inputs are held at explicitly listed constant values in
the testbench; these are fixture inputs, not recovered CPU ROM contents or a
claim that FETCH_0 executes. Other boards' visibility positions remain X;
unknown bits outside the tape's selected mask are ignored, while selected
unknown clock/visibility bits fail. The clock diagnostic does not load DCS,
execute VAX instructions, or establish that the complete CPU self-test passes.

Register-level checks additionally verify actual B CLOCK edges appear after
DC LOW, a captured visibility value survives DC LOW release until the next
strobe, and an unknown selected visibility bit fails. Existing WBUS tests and
fault checks run alongside this diagnostic in the `dpm-diagnostics` CI job.

Artifacts: `reports/diagnostics/clock/execution.json` contains instruction
trace, three comparison results, observed edge counts, byte transactions and
four fault detections. `compile.log`, `rtl.log` and per-fault logs accompany it.
