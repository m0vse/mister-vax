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
