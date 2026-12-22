# Sampled-state FPGA clock adaptation

The native reconstruction retains the DEC clock, gate and latch model. The MiSTer build additionally selects `--clocked-memory --clocked-state`. This operates only on copied files in `build/mister`: original source submodules, native simulation overlays, microcode, diagnostic comparisons and the request-spacing guard stay unchanged.

The [accepted routed fit](mister-fit.md#current-internal-timing-result), commit `7f6ff6c`, passes internal timing: **+0.453 ns setup, +0.192 ns hold, +3.836 ns recovery, +0.820 ns removal**, with **zero unconstrained clocks and zero combinational loops**. External I/O timing and hardware validation remain incomplete. The measurements below record the experiments that identified the required storage and receiver boundaries.

## Why change the FPGA implementation

The first panel fit missed setup by 0.059 ns on an RDM-control-to-TLB RAM path and had eleven unconstrained clock roots. They were the SAC HALT register, E56 base/phase registers, four MIC address-enable registers, CMK snapshot, PRK X-buffer selection, CAK invalidation and UTR status. Data-dependent latch windows and asynchronous controls are not periodic oscillator outputs. Giving them nominal clock periods would not establish timing coverage.

The FPGA adaptation samples the original edge events and level gates on the existing 25 MHz clock:

- D and JK state keeps the original data/enable equations and selected edge. Per-event history detects a sampled rise or fall. D/JK/enable inputs are delayed alongside that event, so the consumer receives the data associated with the detected edge rather than the following fast-clock cycle. A first-sample valid flag avoids inventing initialized data.
- Set/reset and preset/reset priorities remain the original priorities. Control assertions must span a sampling edge; they are sampled controls inside the adapted core.
- Transparent and RS storage becomes fast-clocked state enabled by the original gate conditions. The sampled output can lag the native latch by fast-clock cycles as signals propagate through several state stages.
- RDM/UBI integration boundaries use the same event sampling as the boards. Host register transactions retain their host clock.
- SRAM uses the same rising fast-clock edge as the other adapted state, rather than a half-cycle endpoint. The former CPU clock nets are data/enables, not FPGA clock pins. ROM words and SRAM select/OE/inversion tables remain unchanged.

This is an FPGA latency adaptation, **not electrical or arbitrary-event equivalence**. It is tested at sixteen fast clocks per CPU oscillator period; the SAC base clock itself divides that oscillator by three. Sub-cycle input pulses and original analog propagation delays are outside this contract. External CMI/peripheral integration will need a corresponding interface contract.

## Original hardware checks

- [April 1985 field prints, PDF p.35](https://pbx.sh/files/comet/MP01024_KA750_Field_Maintenance_Print_Set_Apr85a.pdf#page=35), **DPM17 / D-CS-L0002-0-17**: E56 74S112 clock polarities, SAC E69, and E65 gating of B/M/QD clocks. The HALT/Single Tick/Single Step/RUN control encodings remain unchanged.
- [DC617 SAC specification](https://pbx.sh/files/comet/EK-GA750-RM-001/EK-GA750-RM-001-SAC-DC617.pdf), pp.285–298: oscillator/base/M-clock inputs, BASIC CLOCK register and SET CLK, order-controlled state, HALT and service state. The adaptation keeps the existing equations rather than replacing the clock generator with a host-computed instruction counter.
- [MIC source and phase checks](mic-status-protocol.md): DC623 status/snapshot and address-enable state, DC624 prefetch/X-buffer state, DC626/627 cycle state, DC628 status latches, and DC609 address transparency. Gate polarities and implemented event edges are preserved by the generated-source transformation.
- [Intel/Altera design recommendations](https://www.intel.com/programmable/technical-pdfs/683323.pdf#page=73) describe LUT latch hazards and the difficulty of reliable timing analysis with asynchronous logic. This motivates the FPGA adaptation; it does not replace DEC's specification.

The transformation preserves the **implemented** native macro semantics, including the misleading `FF_RESET_N` macro whose existing definition uses a positive clock edge. It does not silently change that edge while changing clock implementation. Native-to-schematic discrepancies remain separate source repairs requiring their own regressions.

## Verification

`check_fpga_state.py` compares adapted storage with original macro implementations for 1,025 settled input/event combinations: both D/JK edges, enables, latch transparency/hold, RS priority and simultaneous reset/preset. It also rejects any remaining non-fast edge clock in generated core sources. Post-fit TimeQuest remains the authority for actual clock coverage and timing.

`check_mister.py` retains all 54 original literal-program comparisons and panel/wrapper tests. `check_fpga_memories.py` compiles the actual generated boards and RDM, samples the fixture's integration boundaries consistently, and executes unchanged ROM IN.INIT and all 124 comparisons of original diagnostic 06B. Reset pulses in that sampled fixture span sampling edges; no expected values or synthetic STOPs are supplied.

`check_fpga_diagnostics.py` compares all other 41 original diagnostics against a native-clock FPGA reference using identical memory primitives. It rejects any new failure or changed failure signature. Existing failures in previously untested FPGA configurations are recorded as failures, not counted as diagnostic passes. Test 003 retains its explicitly isolated RDM WBUS component boundary. DCS execution tests connect the actual recovered control ROM and MIC before FETCH: an absent store supplying zero words has invalid parity and is not a valid hardware startup state. The native diagnostic and fault checks continue independently in the main investigation workflow.

The original sources remain available by omitting `--clocked-state`. Fit summaries retain separate fields for analyzed slack, unconstrained clocks/I/O and combinational loops; a generated RBF alone is not timing closure or a board test.

The sampled build also removes the old display-observer false path: its source state now shares the video PLL clock. The native-clock build retains its separate observation boundary. Timing constraints and build configuration hashes are included in input provenance.

An external MiSTer SDRAM module is available for future memory integration or an alternative memory backend. The current issue is the state/event and memory interface contract, rather than on-chip memory capacity; moving storage alone does not establish that contract.

## Simulation toolchain

The FPGA workflow pins stable Icarus Verilog 13.0 to commit `dfeee909ed9f20b4870dd93423156c0170c0e1ff`, matching the successful local runs. Ubuntu's Icarus 12 aborts internally in `vvp_fun_signal4_sa::recv_vec4` on the generated sampled-state netlist; that abort is not a diagnostic result. The installed simulator is cached by the pinned manifest. The original native CI continues exercising its established distribution toolchain.

## Storage coverage and hold optimization

The first prototype's post-fit report exposed state inside `cycseq.vh` and the DM85S68 output-store latches that the initial source-file-only transformation missed. The complete adaptation includes that shared header, uses per-file register namespaces, and samples the microstack output-store enable. The clock audit now preprocesses the complete generated design before checking sensitivity lists, so included storage cannot escape the audit.

The [DM85S68 model evidence](https://bitsavers.trailing-edge.com/components/national/_dataBooks/1987_National_Random_Access_Memory_Databook.pdf#page=49) and DPM13/DPM14 microstack wiring distinguish the write clock from the output-store level gate. A component regression checks all 16 addresses, unspecified power-up data, write-edge qualification, output hold and output-disable polarity. No RAM contents are seeded by the adaptation.

The first fully timed prototype also exposed short internal MDR hold paths. The sampled build selects `OPTIMIZE_HOLD_TIMING "ALL PATHS"`, the [documented Quartus setting](https://docs.altera.com/r/docs/d815780/17.1/quartus-prime-standard-edition-settings-file-reference-manual/optimize_hold_timing) that lets the fitter add delay to internal hold paths. This changes placement/routing optimization, not functional timing constraints or expected diagnostic values.

## Feedback receiver experiment

Commit `4c4b9c4` fitted with **zero unconstrained clocks**, using 17,013 ALMs (41%) and 950,064 memory bits (17%). Setup still missed by 1.018 ns and hold by 0.142 ns. Two combinational cycles remained (777 and 2,541 routed nodes); their estimated delay contributed 17.868 ns of the worst setup path. The image therefore did not meet the timing gate.

The next experiment samples three feedback boundaries on the same fast clock: exported DPM M/D enables at the MIC receivers, WMUX-zero flags at SRK, and WBUS/ASIO/QSIO receivers at ALK. Receiver widths and bit indices come from the original port declarations, including WBUS[31:30] at ALK. No receiver is initialized to a diagnostic value. Input/output driver equations and native sources remain unchanged.

DPM17 shows MIC MEM STALL at E2 gating the M/D/QD enables and at SAC E69. The [DC615 ALK specification](https://pbx.sh/files/comet/EK-GA750-RM-001/EK-GA750-RM-001-ALK-DC615.pdf), printed pp.15–16, describes WBUS[31:30] as shifter sources and the bidirectional ASIO/QSIO directions. The ALP specification, printed p.63, distinguishes unshifted ALU output from serial shift input and output. SRK's native decode follows the technical description's Figure 2-107 and Table 2-55. These sources establish the original connectivity; **the additional receiver latency is an FPGA adaptation, not a recovered DEC register**. Original ROM initialization and diagnostics must validate the settling contract, and a new routed fit must establish whether every cycle was broken and timing met.

Sampling MEM STALL inside the DPM clock generator regressed original tests 008/009/00C/00D. Isolated runs located the regression at that placement, while the ALK and SRK receivers retained their passes. The experiment instead samples the exported M/D enables on entry to MIC, keeping the DPM clock-generator/SAC feedback untouched. The differential checker now explicitly preserves all forty prior sampled-state passes, including the four improvements over the native-clock FPGA reference; a matching native failure cannot excuse losing one of those passes.

The SRK feedback cut is its WMUX-zero input, rather than its WBUS input: `plmss_43_h` drives the combinational shift decode for PL_MSS and SL_PL_WB, feeding SBUS back into the ALP. SRK WBUS drives registered PL/SL data and status decoding, so sampling it alone does not cut that shift-decode cycle. The experiment keeps SRK WBUS direct and samples the four zero flags.

## Positive slack with residual MIC feedback

[Run 51077409054](https://github.com/m0vse/mister-vax/actions/runs/51077409054), commit `5160ead`, fitted at **+0.654 ns setup, +0.255 ns hold, +4.080 ns recovery and +0.815 ns removal**, with zero unconstrained clocks. It uses 16,773 ALMs (40%) and 950,064 memory bits (17%). Local original ROM initialization/06B passed all 124 comparisons, and forty other sampled-state diagnostics passed; SPA 024 retained its matching baseline failure.

The routed report still identified four small PAD/protection feedback loops and a 173-node MIC loop, so this image was not accepted by the loop gate. The next adaptation samples PAD at the TLB receiver and the implicit PREFETCH order state in PRK. The [DC624 PRK reference](https://pbx.sh/files/comet/EK-GA750-RM-001/EK-GA750-RM-001-PRK-DC624.pdf#page=16), printed p.282, explicitly includes UTRAP H AND PREFETCH L in NO PREFETCH H, with PREFETCH H formed from the two inverted inhibit terms. MIC04 establishes the protection-bit output enable and memory-stall wiring. This preserves those equations while replacing their physical feedback propagation with fast-clock state.

The report collector now includes small-loop warnings (`332125`), in addition to large-loop critical warnings (`332081`). An independent raw-report guard and injected-warning CI regression prevent positive slack and an incomplete JSON summary from concealing a residual loop. External I/O coverage remains 14 input and 84 output paths; no artificial I/O constraints have been added.

## Cache-write feedback receiver

[Run 51082362197](https://github.com/m0vse/mister-vax/actions/runs/51082362197), commit `8a019c5`, removed the PAD/protection and PRK feedback loops. Slack remained positive: setup **+0.467 ns**, hold **+0.247 ns**, recovery **+4.341 ns**, removal **+0.657 ns**; unconstrained clocks remained zero. Local original ROM/06B and the forty previously passing diagnostics still passed. The report exposed one remaining 41-node loop, so the strict gate continued rejecting the image.

That loop runs through PAD[23:20], I/O-address decoding, CAK cache-write control, the cache output gate and the MDR data/address muxes. [MIC05 / D-CS-L0003-0-5, PDF p.67](https://pbx.sh/files/comet/MP01024_KA750_Field_Maintenance_Print_Set_Apr85a.pdf#page=67) shows E38 (74S20) decoding PAD[23:20] to IO ADDRESS L. The [DC627 CAK reference](https://pbx.sh/files/comet/EK-GA750-RM-001/EK-GA750-RM-001-CAK-DC627.pdf), printed p.79, qualifies WRITE CACHE H with IO ADDRESS L. The next experiment samples that single receiver at CAK, preserving the NAND polarity and write-allocation/status equations. This does not change the SRAM select/OE truth tables or introduce memory initialization.

Fit and diagnostics now run as independent CI jobs. Their final provenance gate requires identical complete input-manifest hashes, covering the source revision, generated RTL, ROM, clock/memory mappings and timing configuration. Routing and diagnostic execution can overlap without treating evidence from different builds as interchangeable.

Final acceptance: run `51087127380` passed fit/timing, original ROM/06B, the forty required sampled diagnostic passes and exact fit/simulation manifest equality. Native run `51087127653` also passed. The complete CI manifests match each other, and their generated RTL, configuration, ROM and adaptation hashes match the locally tested CAK-receiver build. SPA 024 remains an explicitly recorded baseline failure; external I/O coverage and physical board validation are still open.
