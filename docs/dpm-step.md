# CPU Clock Single Tick and Step

`python3 scripts/run_step_diagnostic.py` executes original TU58 ECKAB V09.01
**test 005, Test CPU Clock Single Tick and Step**, against the actual
`ka750_dpm` top level. It completes 29 pseudo-instructions and all three tape
comparisons: DISABLE HI NEXT on visibility, captured address 1800 hex after
two ticks, and captured address 18FF hex after one micro-instruction step.

Additional pulse-count checks measure the DPM's real clock outputs:

- Each single tick produces exactly one B CLOCK pulse.
- The two ticks together produce one M CLOCK pulse.
- Single step produces two B CLOCK pulses and one M CLOCK pulse.
- Reasserting HALT does not generate additional pulses.

The original tape verifies address capture, not an exact count of every clock
pulse. These extra checks are reported separately in `pulse_checks`. Five
injected faults must be detected: a lost tick, a lost step, CS address bit0
stuck low, a disconnected CSTRP M CLOCK input, and a tick behaving as RUN.
Reports identify whether the tape comparison or added pulse check detected it.

## SAC correction and individual-module regression

The upstream `dc617_sac` declares `delay_clk_ctrl_reg_h` but never updates it.
The HALT equations therefore continue to see HALT->STEP as a new transition;
a held single-tick request produces repeated clocks instead of one pulse.
Preparation now inserts one falling BASE CLOCK sample of CLK CTRL into that
register. The pinned submodule is unchanged.

The original [DC617 SAC reference](https://pbx.sh/files/comet/EK-GA750-RM-001/EK-GA750-RM-001-SAC-DC617.pdf),
printed pp.291–293 (PDF pp.7–9), was inspected. Section 2.2.15 specifies the
falling BASE CLOCK update of HALT; section 2.2.16 describes synchronized control
inputs. SAC Table 4 distinguishes the previous control value, including
HALT->TICK and HALT->STEP, from a held request. The restored sample supplies that
previous-cycle state at the HALT update. This is a functional implementation
of the documented transition behavior, not a recovered internal gate netlist.

`tests/ka750/clkgen_step_tb.v` tests the clock generator/SAC as an individual
module without RDM, datapath or ROM. It checks eight ticks and four steps,
varying request alignment and checking that a held command does not retrigger.
The Python regression also compiles a version with the added state update
removed and requires it to fail specifically on the single-tick pulse count.
This provides a small reproducible test for reviewing the SAC correction.

## RDM interface additions

The adapter now implements CSAMR writes at F804/F805 and CSTRP reads at
F822/F823. DCSCR bit7 inhibits the DPM's address drivers and enables the RDM's
external address drive. The bus is resolved using the upstream convention
that a released open-collector driver contributes ones. That resolved bus is
also connected to the real DPM `cs_addr_in_h` input.

CSTRP captures the resolved address only at an M CLOCK edge with DCSCR bit2
(TRACE_ENABL) asserted. A CSAMR write cannot directly populate CSTRP. Tests
verify that CSTRP remains unchanged without M CLOCK and retains its capture
when CSAMR subsequently changes. The adapter samples at the ending edge of
the active-low M CLOCK pulse; the physical RDM capture edge remains provisional
because its circuit drawings are unavailable. Both edges see the same forced
address in this diagnostic, so this test cannot settle that timing detail.

The [ECKAA listing](https://bitsavers.trailing-edge.com/pdf/dec/vax/microfiche/750/ECKAA-8.7__VAX_11-750__UDIAG_MONITOR__EP-ECKAA-DL-8.7__JUL_1986_bw.pdf),
PDF p.40, establishes the CSAMR/CSTRP registers and DCSCR bit assignments.
The [ECKAB listing](https://bitsavers.trailing-edge.com/pdf/dec/vax/microfiche/750/ECKAB-9.2__11-750_DPM___MICRO_DIAG__EP-ECKAB-DL-9.2__JUN_1987_bw.pdf),
PDF pp.71–73, preserves V09.01 test 005 and its constants EE/CC/60/AC hex.
The [KA750 print set](https://pbx.sh/files/comet/MP01024_KA750_Field_Maintenance_Print_Set_Apr85a.pdf),
DPM17/DPM21, supplies the clock and visibility wiring described in
[CPU Clock bring-up](dpm-clock.md).

The interpreter now permits repeated INITIALIZE in test 005, as required by
the tape. Initialization remains the explicit fixture reset/DC LOW adapter;
this does not add CPU ROM contents, full UBI power sequencing or VAX instruction
execution. Test 004 and WBUS remain CI regressions.

Artifacts are under `reports/diagnostics/step/`, including the full tape trace,
byte transactions, captured addresses, pulse counts and per-fault detections.
