# KA750 engine resource benchmark

Run `sh bench/fit.sh` from the repository root. Quartus Prime Lite
17.0.2 build 602 targeted the MiSTer Cyclone V 5CSEBA6U23I7. The
engine includes the sequencer, control store, scratchpad, partial
datapath, execution buffer, status registers and serial transmitter.
Separate cache, translation buffer, trap modules, external RAM bridge,
FP750, storage and board logic are outside this fit.

The two comparison builds used identical dense synthetic 6144 × 80
contents and 626 virtual pins including the clock. The synthesis report
identified the original conditional ROM read as asynchronous. The
three-bank layout selects among synchronous outputs using the registered
address. Each 2048 × 80 bank occupies sixteen M10Ks.

| Engine build | Synthesis logic ALUTs | Fitted ALMs | Registers | M10Ks |
| --- | ---: | ---: | ---: | ---: |
| Single array, e59480f | 14,117 | 13,215 | 2,357 | 1 |
| Three banks, virtual clock | 4,326 | 3,406 | 2,277 | 49 |
| Three banks, physical clock, f2fd6db | 4,326 | 3,410 | 2,277 | 49 |

The like-for-like change saved 9,809 ALMs at the cost of 48 M10Ks.
These results compare two layouts of this branch. The dense data is a
stress case for logic-based ROMs. Actual firmware may compress differently.

The physical-clock benchmark uses one automatically assigned clock pin
and 625 virtual data pins. It used 491,728 memory bits, including 208
for the microstack. TimeQuest reported 37.43 MHz at the slow 100 °C
corner, with setup slack of −6.717 ns against a 20 ns period. The 50 MHz
target remains open. This is an isolated placement estimate. An integrated
MiSTer build needs its own clocks, pin constraints and timing analysis.

## Integrated system at 2e87a8d

Run `sh bench/fit.sh system`. This measurement includes the CPU with
translation and trap logic, serial receiver and transmitter, cache and
DDR3 interface. It predates the TU58 register module and boot switch.
With 377 virtual data pins and one physical clock, the same device and
Quartus version used 3,614 of 41,910 ALMs, 2,439 registers, 57 of 553
M10Ks and 563,408 block memory bits. Main RAM is external.

The slow 100 °C corner reached 34.45 MHz. At the benchmark target of
50 MHz, setup slack was −9.027 ns and hold slack was +0.264 ns.
This fit does not establish board timing or account for the MiSTer
framework, FP750, mass storage or complete CPU.

A full-path TimeQuest setup report on this fit traced the slowest
path from the bank 0 control ROM through the scratchpad R address
and read mux, shifter, adder, WBUS selection and zero comparison to
the next control ROM address. The 27.455 ns data path is internal
to the processor. Moving more main memory off chip would not remove it.

## VUPS+ for VAX/VMS

Transfer [VUPS_PLUS.COM](VUPS_PLUS.COM) as text with one DCL command
per record and run `@VUPS_PLUS` from its directory. The filename works
on ODS-2 volumes and leaves any existing `VUPS.COM` in place. The
procedure uses standard DCL and works independently of CPU model.
It has been tested on VAX/VMS 5.5-2 on the CVAX core. The calibration
is for VAX processors.
Run on an otherwise idle machine and keep the VMS version, account,
terminal settings and background services the same.

This fixed-work procedure uses the VAX calibration from the
[traditional VUPS benchmark](https://emu-vm.com/download/vups-com-benchmark/).
It runs three samples of 1,500 increments and conditional branches.
Each sample reports process CPU time in seconds and a VUPS estimate.
The combined score divides the total work by the sum of the three CPU
times, rounding only the final ratio to the nearest 0.01 VUPS.

```text
estimated VUPS = (525 × iterations) / (205 × CPU time in hundredths of a second)
```

The extra digits help compare small changes on the same machine.
DCL version, loop construction and clock accounting all influence the
result. This measures one interpreter workload and cannot establish
overall VAX performance or cycle accuracy.
