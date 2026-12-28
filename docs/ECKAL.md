# Tape 5 on the KA750

Mount BE-S198Q-DE with the processor halted. At the console enter `B DDA0`.
ECKAL V3.4 boots directly. Expect `End of Pass, ECKAL V3.4` followed by
another pass. The original test needs the M9313 even on a machine
without a UNIBUS disk.

## Evidence and implementation

- **Presence check.** ECKAL.MAR line 1073 probes the address register.
  The previous machine halted at 103B/06. The register block covers
  FFF460, FFF462 and FFF464 (UNIBUS octal 772140–772144).
  MP01024, September 1980, scans 137–141, sheets UET01–05 show the
  data latches, register selects, NPR logic and BR4–7 requests.
  [M9313 RTL](../devices/m9313/ka750_m9313.v) drives the existing UI750
  map and DMA port. The UNIBUS boot PROM and electrical parity injection
  are outside the scope of this exerciser model.
- **Test 13.** ECKAL.MAR lines 3189–3217 and 3253–3280 check five
  addresses. A CPU write can populate a cache tag even when the
  physical memory slot is empty. An external write invalidates a
  matching tag even if the memory cycle times out. An instruction
  prefetch must preserve the operand hit indication in CAER.
  See EK-KA750-TD-002 sections 2.5.5–2.5.6. IANDE.MIC scan 916,
  lines 37408–37410, uses MICRO VECTOR? to acknowledge a pending
  write error. Missing this acknowledgement caused a false second
  error while building the machine-check frame and a halt at 0BCA/05.
- **Test 32.** ECKAL.MAR lines 5431–5440 specify that the two NOPs
  and intervening MTPR make the two TB loads use opposite groups.
  The former pseudorandom phase could select the same group twice,
  causing 4D06/06 or 4D36/06. See EK-GA750-RM-001 ADK scan 36,
  MP01024 DPM17 and EK-KA750-TD-002 figure 2-4 and scan 190.
  In free-running mode, an even number of half cycles preserves
  REPLACE. CLKX contributes one extra half cycle. The RTL models
  an accepted fetch that blocks the instruction stream as one extra
  half cycle. This last rule is a timing approximation. The drawings
  specify B CLK and M CLK gating, not a mapping to FPGA memory latency.
  Speculative reads and idle FPGA wait clocks do not change the group.
  TBGDR can force the group and tag hits retain priority.

## Regression

Public CI runs the register, cache, memory, interrupt and replacement
tests from `make test`, including the MOVL and MOVAL collision cases.
The original DEC tape and firmware are local inputs. To run the
complete diagnostic with the MiSTer wrapper and normal TU58 timing,
supply a prepared board directory and the original image.

```sh
make rdm-test RDM_BOARD=build/board RDM_RAM_MB=8 ECKAL_TAPE=/path/to/BE-S198Q-DE.TAP
```

The bench checks the 256 bootstrap longwords, waits for the ECKAL
banner and counts completed or faulted NPR writes. A return to the
console before the pass message fails the test. The 8 MiB run
counted 50 writes. Separate runs using accelerated serial frames
printed eight end-of-pass messages each at 2 and 8 MiB.
