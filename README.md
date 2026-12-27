# KA750 for MiSTer

This branch starts a new VAX-11/750 implementation from DEC hardware
descriptions and observed machine behaviour. The CPU tests run without
external RTL, ROMs or operating system media. The experimental
[MiSTer wrapper](mister/README.md) connects the CPU to DDR3, the HPS
UART, a live front panel above a paper-style console, one TU58 and two MSCP drives.
The system is still under development.

## Running the checks

Run `make test` with Icarus Verilog, `make lint` with Verilator and
`make synth` with Yosys. Synthesis checks generic logic and memory
inference. Run `sh bench/fit.sh` with Python 3 and Quartus on PATH for
a standalone Cyclone V engine fit. It uses virtual pins, a nominal 50 MHz
clock and a dense, deterministic 6K × 80 synthetic ROM to prevent sparse
test data from distorting the storage estimate. Use `sh bench/fit.sh system`
to include the serial receiver, cache and DDR3 bridge. Both targets
include the CPU's translation and trap logic. Neither includes a MiSTer
board wrapper or its clocks, video and HPS connections.

### Integrated power-up test

`ka750_system` wires the CPU, UART and cached DDR3 port together.
The maintenance address input is tied off. The FPGA starts the scratchpad
at zero so the first cache save has defined parity. CPU reset leaves
scratchpad contents intact for microverify to save and restore.
The power-up value is an implementation choice.

`tests/system_tb.sv` runs automatically in `make init`. It drives only
external signals. It supplies an unlocked HALT panel, an idle TU58
transport and 2 MiB of simulated DDR3 with wait states. After the serial
prompt it deposits MOVL #7,R5 and HALT at 200 hex, evicts the line by
writing 1200 hex and requires an external read of 200. It starts at 200,
checks the halt PC and reads back R5. A second run through the power-up
sequence must clear R5 (CMT098 line 5352), preserve R6 and leave the
program intact in memory. See the [MiSTer target](mister/README.md) for console boot and disk tests.

| Component | DEC reference | Verification |
| --- | --- | --- |
| DC628 request and priority logic | EK-GA750-RM-001 pp.383, 391–398, UTR Table 2 | All 22 priority positions and every pair, direct bus and instruction buffer inputs |
| Translation buffer | EK-KA750-TD-002 §2.5.4.1, figures 2-49 through 2-52 | Two groups of 256 entries, validity, parity, aliases, multiple hits and modified-bit traps |
| CCS and microsequencer | EK-KA750-TD-002 §§2.3.1–2.3.5 and CMT098 DEFIN.MIC | 6K × 80 PROM, parity, nested calls, modulo-64 returns, IRD selection, service vectors and external addressing |
| Literal register and selected ALP paths | CMT098 DEFIN.MIC, MACRO.MIC and INIT.MIC pp.147–148 | Inverted long literal, rotated short literals, R.S OR and XOR with zero, gated WBUS writes |
| Microinstruction engine | CMT098 INIT.MIC pp.147–149 and MP.INVALIDATE.TB | D/VA arithmetic, step counter, FLAG1 and zero branches, both TB halves and complete cache initialization |
| Direct-mapped cache | EK-KA750-TD-002 §2.5.5 | 1,024 longwords, aliases, replacement, byte and tag parity, invalidation |
| DC630 register slice | EK-GA750-RM-001 pp.150–153, CMT098 INIT.MIC pp.147–148 | WBUS register operations, startup values and return checks |

The control store accepts a logical 80-bit hex word per address. Run
`python3 tools/split_store.py image.hex` to prepare the three 2,048-word
files `image.hex.0` through `image.hex.2` for the IMAGE prefix `image.hex`.
Make does this automatically. Missing addresses stay unknown. All three
banks are read synchronously with the registered address selecting the
output. The regression compares every word against the flat file and
checks that expansion addresses cannot alias base PROM. The
test and synthesis targets generate a synthetic image. The sequencer
expects externally resolved branch masks, IRD ROM addresses and service
requests. It reports parity faults. Clock stopping, parity recovery, the
patch store and writable control store are still open. An enabled clock
edge represents one microword fetch, without modelling extended cycles.

The input to the translation store is an already rotated PTE. A lookup
takes one FPGA clock. The caller selects the group to fill or invalidate.
A miss can leave a physical frame visible at the mux. Downstream logic
must inhibit the access until a successful retry. The test uses the
system addresses 80002070 and 80142070 observed during VMS startup.
It supplies the refill externally. The microsequencer still needs to drive
this sequence through a memory bus. The engine uses forced group selection
for the diagnostic and alternates groups for unforced fills. This is an
approximation of random replacement. Translated reads and writes lack
access protection checks. Instruction prefetch is held while MME is set.

The status test drives the operations performed by console initialization.
It checks that the PSL holds 041F0000 and ASTLVL holds 4. It does not
execute DEC firmware. Interrupt arbitration and register timing outside
the D-phase commit are still open.

## Provenance

The design references the [DEC KA750 CPU Technical Description](https://bitsavers.org/pdf/dec/vax/750/EK-KA750-TD-002_VAX_750_CPU_Technical_Description_198103.pdf)
and the [DEC gate-array reference and microcode listings](https://bitsavers.org/pdf/dec/vax/750/).
No DEC media are bundled. The development team previously examined a
different implementation. This branch makes no clean-room claim. Its
source and tests are intended to stand on the published descriptions and
reproducible hardware observations. Keep future contributions traceable
to the applicable manual, drawing or measurement.

## Firmware

[DEC microcode credits and snapshot verification](firmware/cmt098/NOTICE.md)
document a local reference copy. No firmware submodule or network access
is required by the design. The component tests use synthetic inputs.

### Checking a local scan

Use `make init INIT_ROWS=/path/to/init.rows` for a manually transcribed
subset of the DEC listing. Prefix each U row with its PDF page number.
See `python3 tests/control_image.py --init` for the input format. Each row
has an address, five four-digit groups and a final nibble. The leading
padding nibble must be zero for this base-store reader. Both parity
groups are checked. Sparse addresses remain undefined in simulation.

The power test starts at 0000, checks all 524,288 delay iterations and
holds ACLO asserted for three polls. With the panel unlocked it checks
CR, LF and % at the transmitter interface and saves 16 seeded registers
at 013C down to 0100 in cache without a CMI write. At 166D the indexed
scratchpad test checks
all 56 physical locations, including the eight dual-port temporaries,
at each of 32 bit positions. Separate runs inject zero-check and fill
faults into all four banks and verify the resulting error codes. The
signed branch uses the subtraction case of the CCBR chart on page 59.

From 15DF, the test writes 48 repeated-nibble patterns through indexed
addresses and checks 20 comparisons with direct addressing. It then
writes all eight dual-port registers via M and reads them via R. A
separate run injects a fault and checks error CE. Finally it reads the
saved registers from cache and verifies R0 through R15 before
entering the XB, IR and OSR test at 17B4. The sequence exercises
VA+4 on successful memory reads and checks that VA finishes at 0140.

The execution buffer follows EK-KA750-TD-002 §§2.5.3.3 and 2.5.9.4.
PC loads flush both longwords. The controller discards stale responses,
rotates the stream per table 2-32 and stalls the consumer when bytes are
missing. Prefetch shares the aligned memory port with data accesses.
The power bench starts four cache tags invalid for early speculative reads
and supplies dummy CMI read data. Saves and test writes remain cache-only.

The walking-bit loop writes 64 patterns through cache, sources both
longwords and reloads the PC for IRD1TST. Each iteration checks the opcode
and first operand specifier. The next test consumes 1, 2, 4 and 1 bytes,
including a longword at offset 3. The DSIZE test then decodes byte R0 and
word deferred R1 and reaches parity test entry 1727. The separate operand
test checks all six HALT size fields and all 14 native mode offsets. Further native
instruction dispatch, remaining operand sizes, translated fetches and prefetch
error handling remain open.

The cache interface test checks delayed CMI responses, write-through, disabled hits, cache-only saves and parity
against EK-KA750-TD-002 §§2.5.5–2.5.6 and figure 2-60. The cache test
injects bad tag and byte parity on write, checks CAER D on the next hit
(CMT098 PDF p.1159), then F on a repeat before service. Inverting all four
byte parity bits models the aggregate data error. The power-up run
then exercises the MDR path. With bad cache parity the read completes
and DC628 request 5 inhibits the MDR consumer at 1674. Vector 0028
saves the microaddress. The handler returns to 1675 without changing PC.
The diagnostic reads and clears MCESR 8 and CAER D through MEMSCR,
then runs the translation buffer tests at 172D and 172F. Each test
enables translation, forces one group, writes bad parity and issues
a read. DC628 request 9 inhibits that read before any cache access.
The test requires TBGPR 5 for group 0, A for group 1, and MCESR 4
for both (EK-KA750-TD-002 fig. 2-59). It disables translation and
executes the deliberately faulty control word at 17FD. Request 1
vectors to 0020 and suppresses the PC update. The handler writes
ERRCOD 1 and returns to 17FE, reaching cache test entry 1733. A second
run from 1727 suppresses injection and must reach 03EF with PC 181.
This covers the diagnostic handler only. Normal machine-check frames,
speculative faults and other error sources remain open.

The cache sweep (PDF pp.1163–1164) clears all 1,024 lines in descending
order. It checks zero and then 32 successive bit fills on every longword.
The bench checks all 33,792 read/write pairs and rejects CMI traffic
during the sweep. MV.END prints the second percent, restores CMI writes,
clears the cache and returns to 081D with the stack balanced. Execution
continues directly through INIT and the HALT panel dispatch. An 8N1
receiver on TX checks all 25 bytes from reset through the input loop
at 0964, including the blank line and the three prompt characters.

```text
%%

00000000  16
>>>
```

An open discrepancy concerns the step counter. On this path the console
routine returns 1 and the R walk runs once. The comment on PDF page 1135
expects zero. A separate test enters at 179C with the reset counter,
checks all 32 positions on both walks and injects R8 and M8 faults to
check the error codes at 03EF. It does not override the reset sequence.

The separate console test enters 081D after the microverify call. It calls 0879,
initializes PSL and runs the TB and cache routines. It returns through
084B, sets ASTLVL, issues PRINIT at 086B, runs 768 IOINIT iterations
and writes the TU58 and console register interfaces. It initializes
SCBB and returns to the panel switch test at 081E. HALT sets PC to 2
and the halt code to 16 hex before reaching console entry 0001. The
test also checks the other three action dispatch addresses. It seeds
every TB slot and cache index, checks each clear in order
and reads everything back. The FPGA serializes each double-entry TB
clear into two writes while holding the microinstruction. This is a
functional implementation of the loop, without original phase timing.
The cache exposes longword fills, lookups and index invalidation.
Write-through, I/O snooping and CMI arbitration still need integration.

### Serial console

The test samples the serial pin at the middle of each bit. After the
first prompt it sends a lowercase h with the high bit set and requires
an uppercase echo. It sends the remaining commands through the same
receiver, checks the serial transcript and checks the R5 write.

```text
00000000  16
>>>H
>>>E/G 5
      G      00000005      00000000
>>>D/G 5 1234ABCD
>>>E/G 5
      G      00000005      1234ABCD
>>>D/P 1FFFFC DEADBEEF
>>>E/P 1FFFFC
      P      001FFFFC      DEADBEEF
>>>D/P 200 1
>>>S 200

00000202  06
>>>C

00000203  06
>>>
```

The little-endian longword at 200 contains NOP, HALT, HALT and a spare
zero. The test checks each IRD1 fetch and the INIT pulse on START.
CONTINUE resumes at 202 without another INIT. Dispatch for these two
opcodes uses MS.NOP and MS.HALT (CMT098 pp.506–507). Both take two
bytes in IRD1. MS.NOP backs up PC by one, while MS.HALT prepares the
PC for console entry. Unknown opcodes stall and assert unsupported.

### Instruction coverage snapshot

CMT098 CHARTS.MIC p.38 lists 248 distinct single-byte instructions
after excluding reserved slots 57, 59–5B, 77 and escape prefixes FD–FF.
Aliases share an opcode. The kernel-mode IRD1 sweep in
`tests/opcode_tb.sv` (part of `make test`) accepting any first
specifier now requires all 248 entries. For every accepted opcode, `make test`
also requires a dispatch followed by another committed IRD1 without
reset or external entry. A separate simulation root in
`tests/native_coverage.sv` combines observations across the synthetic
test benches. This check needs no VMS image or private ROM. A handler
dispatch after an exception also qualifies. The disk run alone observed
152 through the ACBW in the page-fault handler. These observations do not establish
complete addressing-mode, result, fault or restart coverage.

The packed-decimal shift tests exercise left and right shifts, rounding,
overflow, zero sign normalization, register results and destination bounds.
The F and D tests split EMOD results across register and memory destinations
and evaluate POLY with positive, negative and zero arguments. They also
check reserved degrees and a nonzero D low fraction. These use the CPU
microcode paths without an FP750 accelerator.

Addressing coverage is tracked separately. These focused destination
checks in `tests/arithmetic_tb.sv` cover 29 opcode and destination
combinations in 45 executions. They are a subset of the suite.

| Family | Destinations exercised | Combinations | Executions |
| --- | --- | ---: | ---: |
| ADD3, SUB3, BIS3, BIC3, XOR3 at byte, word and longword widths | `@(SP)+` | 15 | 15 |
| CLRB, CLRW, CLRL, CLRQ | `@(SP)+` | 4 | 4 |
| ASHL | Deferred byte, word and long displacements off AP and PC, `(AP)+`, `@(AP)+` | 8 | 8 |
| EMUL | `-(SP)`, `(SP)+` with nine operand triples each | 2 | 18 |

For the deferred stack destinations the pointer consumes four bytes
regardless of result width. The direct EMUL stack destinations move SP
by eight bytes. The tests check memory, register updates and NZVC.

MOVP (DECIMAL.MIC pp.628–630) has six three-digit memory cases covering
preferred and alternate signs, negative zero normalization, carry preservation,
R0–R3 and neighboring bytes. Other lengths and fault restart remain unverified.

The decimal bench exercises EMODF, POLYF, EMODD, POLYD and ASHP
(54–55, 74–75 and F8 hex). Extended instructions on CMT098 p.39 are
outside the single-byte count.

CVTSP and CVTTP (DECIMAL.MIC pp.738–741, 744–752, 759–760,
764–765) use the CVTNP rotator in KA750 Technical Description
Figure 2-103. CI checks 542 conversions, four invalid lengths and
eight malformed inputs through the reserved operand entry. The packed
result determines N and Z. A negative value truncated to zero retains
a minus sign in memory with Z and V set and N clear.

CVTPS and CVTPT (DECIMAL.MIC pp.736–737, 742–743, 753–760,
764–765) use the CVTPN rotator in KA750 Technical Description
Figure 2-102. CI checks 542 conversions and four invalid lengths.
The tests exercise all length values, all six packed signs, zero
padding, truncation and a translation table indexed by the original
last byte. The source determines N and Z even when digits are lost.

MULP (DECIMAL.MIC pp.666–677, 788–789, 810, 813) converts each
eight-digit multiplier chunk to binary and accumulates packed partial
products by doubling and adding. The test bench uses a 256-bit binary
reference to check 140 products, including 31-by-31-digit multiplication,
overflow beyond the accumulator and every destination length. It also
checks three invalid lengths. These cases use register-deferred addresses
with decimal overflow traps disabled.

ADDP4, SUBP4, ADDP6 and SUBP6 share the DECIMAL.MIC routines
on pp.640–641, 649–662 and 801–809. CI compares 472 signed results
against binary addition and subtraction. Cases cover all 32 destination
lengths, carry and borrow across longwords, cancellation, truncation,
register results and condition codes. Ten invalid lengths check the
reserved operand path. The tests use register-deferred addresses
with decimal overflow traps disabled.

CVTLP (DECIMAL.MIC pp.723–729) doubles a packed accumulator and
adds each source bit. CI compares the resulting bytes with decimal
division for seven signed inputs at all 32 valid lengths. It checks
condition codes, R0–R3, surrounding bytes and two invalid lengths.
These cases use a register source and a register-deferred destination
with decimal overflow traps disabled.

CVTPL (DECIMAL.MIC pp.730–735) reads packed bytes, rotates out each
digit and forms the signed longword using shifts and adds. The bench
checks 407 results across lengths 0–31, all six sign codes, register
and memory destinations, postincrement and signed overflow. Two
invalid lengths fault before conversion. Two additional tests enter
with FPD and saved R0–R3 to check that only the destination write
repeats. These do not exercise the entire page-fault handler or
the integer overflow trap with IV enabled.

CMPP3 (DECIMAL.MIC pp.628,633–638) shares MOVP operand setup. It
saves each operand's sign before subtracting the packed magnitudes.
The 461 comparison cases include every length from 0 to 31 digits,
both signs of zero, alternate signs, and differences at either end
of the digit string. They check NZVC, R0–R3, source preservation
and the absence of memory writes.

CMPP4 (DECIMAL.MIC pp.640–647,791) compares operand lengths, scans
extra leading bytes through the instruction buffer and reuses CMPP3
for matching widths. The 186 cases include both orders of unequal
length, zero padding and significant leading digits. Four additional
CMPP3/4 cases check the reserved-operand fault before FPD or register
updates when a length exceeds 31.

INDEX (MISQUE.MIC pp.508–509, IANDE.MIC pp.912,948) uses the
shared integer multiplier. The 32 cases include signed extremes,
wraparound, register, literal and autoincrement sources, and both
register and memory results. Out-of-range cases check the completed
write before trap entry and the arithmetic handler's code 7, saved PC
and PSL on the kernel stack.

ADDD2, ADDD3, SUBD2 and SUBD3 (FLOAT.MIC pp.305–330 and OSR.MIC
pp.1122–1123) share the D-floating arithmetic path. The 136 directed
cases check both halves of register and memory results, condition codes,
operand preservation and the two longword writes. They cover cancellation,
rounding, exponent differences and borrow propagation. Floating exceptions,
restart and other destination modes still need separate tests.

DIVD2 and DIVD3 (FLOAT.MIC pp.344–349) propagate the low remainder
carry or borrow and shifted bit into the high half. The bench checks
the 58 quotient steps for nonzero operands, 160 register and memory
results against integer division or fixed vectors, and 16 zero-divisor
and reserved-operand fault entries. Exponent traps remain unverified.

MULD2 and MULD3 (FLOAT.MIC pp.332–342) use four 32-bit partial
products. The bench exercises both register and memory forms with
168 cases, checking rounding and cross-product carries against an
independent 112-bit integer product. Exponent traps remain unverified.

ACBD (FLOAT.MIC pp.325,371–373) shares the D adder and ACBF branch
exit. If the signed high halves compare equal, microcode compares the
rotated low fractions as unsigned values. Tests exercise register and
memory operands, both increment signs, zero, backward displacement,
carry preservation and reserved operands in all three positions.

ACBF (FLOAT.MIC pp.367–370) uses the F-floating adder and Q/D signed
comparison. The decimal bench covers positive and negative steps,
both-negative comparisons, equality, carry preservation, register and
memory destinations, forward and backward displacements, and reserved
operand entry before writeback.

The time-of-year clock (TODR, IPR 1B) follows MP01024 L0004 sheets
UBI 1 and 2. E39 routes WBUS 16 to counter select 1 and WBUS 17
to select 0. Thus selectors 0–3 return bytes 3, 1, 2, 0, differing
from the table on EK-KA750-TD-002 p.2-252. The MFPR sequence in
CMT098 pp.877 and 880–882 reconstructs the elapsed count and adds
the initial time written by MTPR (pp.860 and 868). Tests cover
an unset clock, a tick between samples, six failed attempts and wrap.
The clock retains state through CPU reset while the FPGA remains
configured. Reloading the FPGA loses the time.

**Backlog — retain time across core reloads.** Use a valid MiSTer RTC
sample at cold configuration to initialise the 11/750 time-of-year clock.
Keep the unset state when host time is unavailable. Test cold boot, year
rollover, CPU reset and reload, and confirm that later host updates never
overwrite a running guest's MTPR TODR setting.

The arithmetic bench sweeps widths 0–32 with register and memory
bases for FFS, FFC, CMPV, CMPZV, EXTV and EXTZV. CMT098 VIELD.MIC
p.442 dispatches zero width through OS.VADD without fetching the
field. At width 33 the bench checks entry to the reserved operand
handler before data access. CASEB/W/L tests include a PC-relative
indexed selector at each scale, both taking the final table entry
and skipping the table (pp.474–475 and 1092–1095).

The arithmetic bench checks SBWC (INTLOG p.218) with both values of
the incoming borrow and with register, aligned and split destinations.
FFC (VIELD pp.438–439) shares the FFS extraction path and isolates
the first clear bit with (field + 1) AND NOT field. For sizes below
32 the position is compared with the field length. At size 32 a
zero result indicates exhaustion. BISPSW and BICPSW (MISQUE p.517)
check mask bits 15–8 before changing the controls and condition codes.
The invalid-mask cases stop at the reserved operand entry.

CVTFD follows FLOAT.MIC pp.274 and 291. The register and memory
tests check the low longword, zero extension of the fraction,
normalization of dirty zeros, condition codes and reserved operands.

CMPF and CMPD use the base CPU sequences on FLOAT.MIC pp.268–272.
CHARTS.MIC p.50 note 2 specifies the carry test when the first
16 bits tie. CMPD also compares the rotated trailing fraction when
the leading longwords match. Tests include both signs, dirty zeros,
reserved operands and all 169 pairings of thirteen source modes per
format. These include register, short literal, immediate, register
deferred, PC-relative and base displacement, autoincrement,
autodecrement, absolute, deferred PC-relative, deferred base
displacement, autoincrement deferred and indexed register deferred.
The tests check both base registers after execution. OSR.MIC
pp.1108 and 1113 use distinct F and D indexed exits. IRDX must
remember that the first operand was indexed after OS.BOA replaces
OSR with the base specifier. CI also checks 1,352 arithmetic source
pairs and 112 memory source cases for conversion, move, negate and
test instructions. A further 14 CMPD cases cover deferred
stack and PC displacements of all three widths and deferred stack
autoincrement with different trailing fractions. These operations
work without the FP750.

FLOAT.MIC pp.262–267 places MOVF/D, MNEGF/D and TSTF/D in the
base processor. CI checks register operands, short literals, nonzero
fractions with zero exponent, sign inversion, reserved operand entry
and the different carry rules for moves and negates. For memory destinations
OS.WRT2 saves MDR in Q. Include 030D, 0315 and 031D from pp.262, 263
and 265 to restore it after address calculation. CI covers the AACRT060
verification sequence `70 08 60` (MOVD of 1.0 to (R0)) across a fetch
boundary, autoincrement, displacement and indexed stores. The indexed
case checks the second D longword survives use of MDR for the scaled index.
OS.FRED and
OS.DRED (pp.1114–1115,1119–1121) read immediate, register-deferred,
PC-relative and displaced sources. D-format memory reads save the
low longword in TEMP1 before MDR receives the high longword. The optional
FP750 uses the OS.FRED and OS.MOD transfers in CMT098 pp.1091–1097,
1102–1104 and 1114–1115 to send F operands before MDR is overwritten.
For D arithmetic include OS.FIDRED and OS.FIDMOD on scans 1127–1131,
the indirect and increment returns on 1124 and shared OS.QRED and
OS.DMOD routines. Order 2 at 01B3 marks the following MBUS transfer
as a short literal (MP01269 FPA15). It can also deliver the high
longword of the preceding operand.

CI checks all 169 source pairs for add, subtract, multiply, divide and
compare in each precision. Two-operand arithmetic exercises 11 writable
modes per source, including indexed and deferred addressing. The D
tests check both writes, including nonzero low fraction bits. A further
192 ADDD3 cases cover every short literal in either or both positions.
The arithmetic controller still uses decoded operations in place of
the unrecovered FP750 control PROMs.

MPRCHM pp.855–859 and 875–876 route MFPR and MTPR through the
shared SELECT.IPR subroutine. The tests read, replace and read back
each of KSP, ESP, SSP, USP and ISP on both the kernel and interrupt
stacks. Only the active KSP or ISP aliases R14. Tests check all five
saved slots after every write.

MPRCHM.MIC pp.877–879 and 883 cover the kernel's MFPR reads of
ACCS, TBDR, CADR, MCESR, CAER and CMIERR. ACCS returns zero in
the base build or with FP750 absent, and one with FP750 installed.
The original MPRCHM.MIC branch selects the corresponding constant.
Although EK-KA750-TD-002 table 1-5 lists ACCS as read-only, the later
CMT098 listing implements MTPR ACCS at 0DE8 and 0E90. Lines 35114–35115
and 35551 load PL with 10 and pass bit 15 of the source to the FP750
enable latch via WBUS bit 5. This changes instruction dispatch while
MFPR still reports physical presence. Reset assumes an installed FP750
is enabled. The exact power-up state remains unverified.
CMIERR builds a longword from memory scratch selectors E, 1, 2,
D, C and 9 in that order. The arithmetic bench combines saved mode,
vector status, translation parity and NXM into 00041A08 hex and checks
one longword store, autoincrement and condition codes. Unmodelled
error inputs remain zero in the system.

The ASTLVL register round-trip covers levels 0–4, source masking,
MFPR extraction and condition codes (MPRCHM pp.860,865,876,879).
Levels 5–7 still need the reserved operand path. The arithmetic
bench also exercises ROTL with an indexed longword source (OS.RED
p.1092) and counts on both sides of the 32-bit boundary. Indexed
PUSHL scales a longword index by four. EXTV uses byte indexing via
OS.VADD (pp.1108–1109), including fields spanning two longwords.

The mapped JSB regression uses an invalid target page. CMT098 p.479
combines the return address store and IRD1 at 0774. When XB is empty,
the FPGA completes the store and clears the DC616 backup pointer
before dispatch through the plain IRD1 at 0722. The test checks
the saved PC at 80000DFC and four exception words below it. With
the old ordering the missing target opcode prevented the push, so
RSB later consumed a caller's data word as a return address.

The mapped CMPB regression reproduces a split instruction fetch in
DCL. CMPB #59,R8 compares equal at 800011FC. BNEQ starts at 800011FF
and its displacement lies on an invalid page. INTLOG.MIC p.208
combines CCOP1 with IRD1 at 006E. The compare must finish before
the fetch fault saves PSL with Z set and the PC pointing to BNEQ.
Otherwise DCL rejects the semicolon in OPERATOR.LOG;* after REI.
BITB and TSTB cover the same boundary with a masked zero and a
negative byte. All three tests also check that R8 is unchanged.
In a local VMS V4.6 restore from the VAXVMS047A kit, the corrected
engine reached the installation date prompt without the previous
DCL DIRECT and PARMDEL warnings. This used accelerated idle ticks
and a private disk copy, outside CI.

The mapped MOVW cases end at the last byte before an invalid
instruction page. INTLOG.MIC p.210 combines WRITE.NOTREG with IRD1
at 00EE and 00F1. The tests check the memory lanes or the retained
high half of R8, the saved flags, PC and fault VA. This matters in
SYSINIT.EXE where MOVW at A3F9 must store the descriptor length for
SYS$TOPSYS before execution faults on the next opcode at A400.

BSBW (CMT098 p.476) pushes at 076F before branching through 0723
to 0722. The companion mapped regression verifies that a target
fetch trap clears the backup pointer even without a successful
opcode fetch. Otherwise DC616 rollback restores the old SP and
the exception PSL overwrites the saved return PC.

The REI tests include a user AST pending on a return from kernel
mode. IANDE.MIC p.967 posts bit 2 of SISR and recomputes the software
interrupt level on return to user mode. A return to supervisor mode
with the same AST level leaves SISR clear.

The next program at 204 executes MOVL R5,R6, MOVL #42,R7 (decimal),
MOVL #9234ABCD,R8 (hex) and HALT. The bench checks all three results,
the negative flag in the saved PSL and the serial E/G 8 response. At
214 the next program runs INCL R6, DECL R7 and HALT. The IRDx entries
for these two unary operations inhibit the specifier load, preserving
the register number. These tests use register destinations R0–R14 and
the normal native dispatch table without FPD or FPA. They do not yet
cover PC destinations or integer overflow traps.

The program at 21C loads R9 with 3, decrements it and branches back
with BNEQ until R9 reaches zero. BRB skips an early HALT and the
console reports PC 228. The decoder test covers all 256 opcodes
and all 16 NZVC inputs. CMT098 pp.456–458 provide the branch paths.
For BGTR and BLEQ the
[VAX instruction reference, p.200](https://docs.vmssoftware.com/docs/VAX_MACRO_INSTRUCTION_SET_REF.pdf#page=200)
specifies N OR Z. EK-GA750-RM-001 p.94 appears to print N OR V for
14 and 15. This implementation follows the instruction reference.

The program at 228 writes R5 to (R1), copies (R1) to (R2), then
loads (R2) into R3. It verifies both halves of the DDR3 beat and
examines the copy with E/P 404. The program at 234 checks postincrement
and predecrement on both operands, negative byte displacement, word and
longword displacements, absolute and PC-relative references. Each
address and direction is checked through delayed memory responses.
Displacement width follows EK-KA750-TD-002 table 2-21. The data accesses
are aligned longwords. Register rollback on faults is still open.

The program at 26C follows pointers with deferred postincrement,
negative byte displacement and PC-relative word displacement. CMT098
0496 and 04DD save the prior MDR while reading a pointer. The memory
port buffers the response until retirement so the pointer cannot
replace the source value before the copy to Q.

The physical memory test runs the console transcript twice against
a simulated 2 MiB DDR3 slave. One run uses ka750_ddram directly.
The other uses ka750_main_memory with the 4 KiB write-through cache.
Both must complete all 48 external writes. FPGA cache tags start invalid
with odd parity because XB can prefetch before INIT clears the cache.
An outstanding read can finish during a clear without filling the cache.
The bridge test covers both paths with 2 and 14 MiB limits. It checks the last aligned
longword, holds off commands and delays the read response. The bridge
implements single-beat transfers on [MiSTer's DDRAM port](https://github.com/MiSTer-devel/Template_MiSTer/blob/master/sys/emu_ports.vh)
using the [system wrapper's waitrequest and readdatavalid signals](https://github.com/MiSTer-devel/Template_MiSTer/blob/master/sys/sys_top.v).
The FPGA keeps only one transaction in flight. It selects a 32-bit half
of a 64-bit beat using address bit 2 and write byte enables. An accepted
read is drained on CPU reset. The board wrapper uses 1 to 14 MiB (default 2 MiB) of the core DDR3
window at 30000000 hex. The direct DDR port and controller retain
the configured bounds checks.

The MS750 controller at F20000–F2000B uses the L0011 map from
EK-MS750-TD-001 §§3.6 and 3.19 and tables 3-3, 3-4, 3-6 and 3-7.
CSR2 reports contiguous boards from slot 11 up to 2 MiB on L0011.
For larger configurations DEC ECKAM 3.2 (EP-ECKAM-DL-3.2, pp. 7–8,
listing lines 1788–1814) tests controller bits 25 and 24 and eight
two-bit slot codes. The 4, 6 and 8 MiB settings use L0016 with M8750
boards. The 10, 12 and 14 MiB settings use L0022 with M7199 boards
first, followed by M8750 boards as required. For example 14 MiB gives
CSR2 03000295 hex after a full write (4+4+4+1+1 MiB). The cold bit
clears on the first completed full RAM longword write. CSR1 stores the
documented fields. The DDR path models error-free memory, so CSR0
stays clear. ECC generation, fault injection, interrupts, battery backup
and controller-specific error reporting are outstanding.

The separate bridge test exercises 2 and 14 MiB limits. Neither
configuration allocates the VAX memory array in FPGA block RAM.
The port implements physical BUS 10, 14 and 18 hex for byte, word and
longword operands within a single CMI beat (EK-KA750-TD-002 pp. 2-133
to 2-135 and fig. 2-63). It holds a request until acknowledgement
and records completion across a CPU pause. Partial writes merge on
a cache hit and preserve conflicting lines on a miss (§2.5.5). The
same mask selects bytes in either half of the 64-bit DDR3 beat. For the forced parity write
with ALPCTL/NOP the model assumes zero for undriven data. The test
only observes the parity status. Crossing physical word and longword references use the DC628
unaligned vectors 0021 and 0025 (CMT098 pp.975–978). The first and
second transfers follow BUS 02/06 or 0C/0A. The handler restores VA and
retries with bus cycles inhibited as specified in EK-KA750-TD-002 table
2-1. Tests count the transfers and check the surrounding bytes at every
offset. Mapped page-crossing writes take 0027. MM.PB.PROBE saves WDR
and probes VA+8 before writing either half (CMT098 pp.718,978–980).
The MOVQ regression covers a resident translation, a second-page miss
with PTE dirty-bit update and a denied probe through ACV entry. Full
fault recovery and cross-page write unlock remain open.
CMI arbitration and ECC remain open.

The isolated console bench supplies a sample TU58 CSR and checks the
cold-start bit update. The integrated test uses ka750_tu58. CMT098
table 3 (scan p.64) specifies data, transmitter status, receiver status
and command/status at TRAR 0–3. The interface uses WBUS bits 23–16.
The interrupt flow on scan p.936 checks receiver DONE and IE before
the transmitter request. The module exposes a combined request.
CPU interrupt delivery remains open. Byte
handshakes model the serial link. The test assumes enabling an already
ready transmitter raises a request. Exact device timing is unverified.

The transmitter uses 8N1 with a configurable clock divisor. Ready stays
low until the stop bit completes. The receiver supplies a one-byte
valid/take interface. The test uses eight clocks per bit for speed.

CI uses synthetic operations. The local run uses 536 rows from PDF pages
134–135, 137–138, 145–147, 152–156, 159–161, 164–171, 178–180, 182–183,
188–190, 194–200, 202, 210, 216, 218, 456–458, 506–507, 872–874, 923, 925, 930,
1091–1093, 1102, 1107, 1112–1113 and 1134–1165.
The ambiguous glyphs at 09F6 and 0A2B were interpreted as ERRCOD
(MSRC B) and the one at 088E as WX_S using the source operations.
At 08C1 the printed destination is 0FE7. This differs from the local
source transcription. The scan at 16D6 reads 5E for the M fill error,
where the partial transcription says 5F. At 16D7 the first group was
read as 0887 based on the M write from Q and parity. These checks do not establish a bit-exact ROM.

The engine still needs additional microverify fault paths, full
console command handling, interrupt service, TU58 boot and hardware
integration. Tests supply zero for unimplemented memory status bits and
exercise an unlocked panel with no timer service. Control store parity
inhibits retirement and invokes the trap handler. The listing importer
requires the suffix ` # PAR1/1,PAR2/0` for the deliberate parity error on
PDF page 1162. It checks address 17FD, the two forced bits and both
parity syndromes before allowing that exception.

`python3 tools/cmt098.py --survey scan.txt` reports candidate rows in
page-prefixed OCR text. Even a unique match with good parity can contain
a wrong address or multiple wrong bits. Compare the row with the printed
page before adding it to a local image.

### Boot selector

The isolated boot test follows CMT098 scan pp.136–137, lines 5435–5477.
It verifies R1 = F28000 for the Massbus adapter and R2 = FFE000 for
the Unibus I/O page. FPS2 uses the electrical switch encoding 3, 2, 1, 0
for A, B, C, D, selecting byte offsets 0, 100, 200, 300 hex. The CPU
fetches a word through XB and reports code 14 for FFFF. Two other
headers exercise the handoff to BO.IRD1_SUB. At 0830 the scan reads
CC37, matching the FPDOFFSET destination and the adjacent 0831.

The fixture enters the microprogram before and after BO.BOOT_SUB and
supplies test headers at a known PC. It bypasses the memory search and
adapter initialization. No device ROM or operating system is booted.

A separate run in the same bench enters at 080E and follows the actual
call to BO.BOOT_SUB. It checks dispatch slot 2, cache disable and 16,384
delayed longword reads at 0 through FFFC. It reaches 082C before the
write tests. In the local CMT098 scan p.140 ends at line 5608 and p.141
starts at 5717. The intervening BO.READ_SUB and adapter code are missing.

For this bench only, tests/boot_readback.py creates a separate walk.hex
with a synthetic longword read, comparison against Q and return −2 as
documented by the callers. It refuses to overwrite existing words.
The write loop checks zero, all ones, a walking one and a walking zero
at FFFC. It verifies all 66 bus writes and readbacks and injects a fault
on the ninth comparison. The failure sentinel only tests the substitute
comparison. The DEC fault path remains open. The board test continues
through a reconstructed BO.BOOT_SUB map initialization and ROM copy.
VMB performs its own initialization later in the boot.

### UI750 address map

The standard adapter decodes F30800–F30FFF as 512 longword registers
(EK-UI750-TD-001 §§2.5.1–2.5.3, figures 2-4 through 2-8). Each stores
a valid bit, byte offset, two path bits and a 15-bit physical page.
A standalone test exercises all entries and the extra lookup when an
offset crosses a page. Mismatched control bits reject that translation.
MAP writes require a full longword. CPU requests take priority until
DMA owns a beat. A stalled beat keeps ownership through device reset.

The UI750 also decodes the CSR window at F30000–F307FF. Bits 4:2
select CSR1–3 at F30004, F30008 and F3000C. Unused selections
including F30000 acknowledge reads with zero, an assumption based on
the ADDC decode and the VMS slot probe (UI750 TD §§2.5.3.1–3,
figs.2-8 through 2-10). Each path has separate NXM and UCE flags
with write-one clearing. NXM blocks further DMA on that path.
Tests check the direct path, all three buffered path selections,
error recovery, byte enables and purge while DDR is stalled.
The aligned word model drains every transfer before acknowledgement.
Purge waits for that drain. Combining multiple writes in the original
BDP byte buffers and odd-address word transfers remain open.

MTPR IORESET uses the uninterrupted path on CMT098 pp.862 and 871.
The public arithmetic test checks 400 iterations with two IOINIT cycles
each. The local CON03 bench checks that VMB clears 496 entries in
order without DDR accesses. The remaining 16 entries correspond to
the I/O page. VMB probes 121 addresses from FC0000 through FFC000
in steps of 0800. Each absent read sets BER bit 3 in the frame at
SP+24 hex. VMB tests this bit at 489E to distinguish missing memory
from other errors. Writing MCESR bit 3 clears BER (EK-KA750-TD-002
pp.33,214,227,229 and CHARTS.MIC CMIERR). This covers read timeouts.
Write errors, lost errors and ECC status are still open.

The scan uses register-index ACBL. The synthetic tests cover ACBB,
ACBW and ACBL in both directions and check overflow and preserved
carry (CONTRL.MIC pp.467–469). Memory ACB tests include register
deferred and autoincrement ACBL with a negative step, plus indexed
PC-relative deferred ACBW. The VMS fault handler uses this last form
at 80006750 to increment the word at 80115726 from 5 to 6.
VMB calls the DU driver at 080C.
The driver reads MAPEN (MPRCHM.MIC pp.878,883), maps physical frames
4 and 5 at F30FB8 and F30FBC, then issues a zero word write to FFF468
at PC 088E. Its delay loop uses MULL3 and SOBGTR (SP). The arithmetic
tests cover signed three-operand multiplication in all three widths,
register and register-deferred SOB counters and autoincrement packet
writes (CMT098 pp.222,472–473,1110).

### UDA50 initialization

The CON03 bench requires VMB to complete the four IP/SA steps at FFF468
and FFF46A. It checks the configuration, ring address and GO writes.
The controller reads UNIBUS 3DD84 and clears six words starting at
3DD80. These reach physical RAM at 0984 and 0980 through MAP entry 494.
VMB then posts its first SET CONTROLLER CHARACTERISTICS command,
with command and response addresses 3DD90 and 3DDC4. The test checks
both descriptors and the packet at the first IP poll.
The public UDA test also exercises wrap, purge/poll, invalid maps,
noncontiguous pages, RAM stalls, bus errors and reset during DMA.

See [UNIBUS Port Description](https://bitsavers.trailing-edge.com/pdf/dec/disc/uda50/AA-L621A-TK_UnibusPortDescription_1982.pdf#page=36)
and [UDA50 User's Guide](https://bitsavers.trailing-edge.com/pdf/dec/disc/uda50/EK-UDA50-UG-002_UDA50_Users_Guide_Oct82.pdf#page=46).
The UDA50 uses the factory BR5 priority plug (EK-UDA50-UG-002
section 2.3.4). The port requests one interrupt per enabled initialization
step. UI750 pp.71–74 and KA750 TD pp.191,197,205 describe the grant
stall and CMI write vector. The model uses two stall cycles with a
single requester. Microvector 003A issues the grant, reads MEMSCR 2
and adds the word in MDR to SCBB (IANDE.MIC pp.909,937–938). CI
checks the A4FF configuration, vector 1FC plus UBI offset 200, masking
at IPL 15, the saved frame, handler IPL and REI. The version byte
defaults to zero. Passive release, other BR levels and full BDP
buffering remain open.

### MSCP disk bootstrap

The server fetches ring descriptors and packets through the
UI750. It returns the command slot after packet fetch and the response
slot after writing the end message. It supports one outstanding
operation, SCC, GET UNIT STATUS, AVAILABLE, ONLINE, DETERMINE ACCESS
PATHS, ERASE, aligned READ and aligned WRITE on DU0 and optional DU1.
For these single-path disks, DETERMINE ACCESS PATHS (AA-L619A-TK
§6.8, pp.88–89) returns a 12-byte success response for present media.
It leaves both drives' online states unchanged and sends no attention.

GET UNIT STATUS distinguishes unknown units, absent media, available
and online media. DU0 is always configured. Mounting an image adds
DU1 and ejecting it removes DU1. Next Unit returns the lowest known
unit at or above the requested number, wrapping to DU0. The unit
serials are 1 and 2. Each drive has independent capacity, protection
and online state. AVAILABLE releases only the addressed unit and keeps
its image mounted. Another ONLINE is required for data transfers.
The model has one class driver and no mechanical spin-down delay.
The flat image reports 17 sectors per track, 15 tracks per group
and one group per cylinder. GET UNIT STATUS also reports a single
one-block Replacement and Caching Table (RCT) and no replacement
sectors. MSCP §§4.11–4.13 require a first control block even with
no bad block replacement. Its LBN equals the ONLINE capacity, so
the image size and host data are unchanged. A mount starts with a
clean control block and no pending replacement. A full-block WRITE
updates a separate bank per drive only after the entire DMA succeeds.
Compare reads the stored data back. The RCT survives AVAILABLE and
ONLINE, but is volatile across media changes and core reloads.
Persistent RCT updates remain unimplemented.

Each DU drive accepts software write protection via SET UNIT CHARACTERISTICS
(opcode 0A) or its first ONLINE. Modifier 0004 copies unit flag 1000.
Repeated ONLINE leaves the setting alone. AVAILABLE releases the lock.
GET UNIT STATUS reports both protection flags. Software protection rejects
WRITE and ERASE with status 1006 before data DMA, including RCT writes.
A read-only mount retains hardware flag 2000 and status 2006 even if the
guest clears software protection (AA-L619A-TK §§4.13, 6.17 and Appendix A).

Ring and packet access failures set SA. A data-buffer
fault reports the byte count transferred in the MSCP end message.
The UNIBUS buffer descriptor uses bits 17–0 for DMA, reserves bits
23–18 and selects the adapter channel in bits 31–24 (UNIBUS Port
Description §5, scan pp.25–26). The current paths have no retained
data requiring a host purge.

ERASE (opcode 12 hex, AA-L619A-TK §6.9) supplies zeros internally
without issuing host data DMA. VMS uses it while restoring the library
saveset. Like WRITE, a partial final sector is padded with zeros, and
a failed flush reports only bytes from earlier acknowledged sectors.
Force Error still needs persistent per-sector metadata.

A nonzero vector enables normal interrupts independently of the
initialization IE bit. For an F-marked descriptor the port checks
ownership of the preceding slot after returning the current slot.
On a full-to-not-full command ring or an empty-to-nonempty response
ring, it writes 1 at ring base minus 4 or minus 2 respectively, then
requests BR5. The host clears these flags. CI exercises polling,
ring wrap, singleton rings, suppressed notifications, indicator DMA
failure and acknowledgement concurrent with a new interrupt. See
[DEC UNIBUS Port Description](https://bitsavers.trailing-edge.com/pdf/dec/disc/uda50/AA-L621A-TK_UnibusPortDescription_1982.pdf#page=16)
§§4.1.1–2, 4.2.3 and the step 1 vector field on scan p.37.

See [DEC MSCP Basic Disk Functions](https://bitsavers.trailing-edge.com/pdf/dec/disc/uda50/AA-L619A-TK_MSCP_BasicDiscFnsV1.2_Apr82.pdf#page=111)
§§4.16–4.17, 5.3–5.6, 6.5, 6.12, 6.13, 6.16, 6.18–6.19 and appendices A–C.

The disk port uses a separate byte-wide image interface. A mount pulse
latches the raw image capacity in 512-byte sectors. Both drives identify as
an RD54 (model 13, media 25644036, as in
[SIMH's RQ definitions](https://github.com/simh/simh/blob/master/PDP11/pdp11_rq.c)).
This is a protocol model. The RD54 profile with the UDA50 port is a
simulation choice. Controller serial 1, a 60-second reported timeout
and two initial credits are implementation choices. Host timeout
enforcement, attention messages and verification on a physical MiSTer are pending.

The adapter samples the shared `disk_size` and `disk_readonly` on each
unit's `disk_mount` pulse. Bits 0 and 1 of the mount, read, write
request and acknowledgement ports correspond to DU0 and DU1. The two
units share one sector RAM, LBA and data bus. For writes it gathers
host words via UI750 DMA and offers the sector on `disk_send` and
`disk_out` for MiSTer's sd_wr and sd_buff_din. Short final writes
zero-fill the tail following [SIMH's RQ convention](https://github.com/simh/simh/blob/master/PDP11/pdp11_rq.c#L2292-L2299).
A failed write counts only acknowledged sectors, requiring successful
readback when Compare is set. Compare re-fetches the host data and
retries once on mismatch unless Suppress Error Recovery is set.
Force Error requires metadata unavailable in a flat image and is
rejected. An acknowledgement cannot establish filesystem durability.
Changing media interrupts a transfer and can leave partial writes.
CI copies one sector from a protected source into a disposable
four-sector image and checks the readback. It also exercises a remount
of the other unit during a read. The local VMS boot fixture
always opens its source image read-only.

The optional local `make dd-file` argument `DISK=/path/to/VAXVMS047A.dsk`
uses the 311200-sector VMS image with SHA-256
`fe97b031b646df4436119c121d234f1fdf1b79abcca175adbd4d622a04a7814f`.
The test compares the first 23 bootstrap READs against the image after DMA
completion. LBN 1 (home block) and 25FF6 (INDEXF.SYS header) each
land at physical 50018. LBN 25FF9 (000000.DIR header) lands at 8600.
The 1024-byte directory read at 25FCE starts at 503EC and crosses two
512-byte map boundaries. VMB then follows SYS0.DIR and SYSEXE.DIR,
reads the SYSBOOT.EXE header at 26002 and loads all 93 sectors
(47,616 bytes) starting at LBN 5D into RAM at 4600. The bench checks
the entry opcode and stack pointer. SYSBOOT reads the SYS.EXE file
header at 26005 and the first data block at 114 into 11C00, then
executes through 66BA. This path uses width-sensitive INC/DEC,
deferred ADDL2 and MOVQ to an autoincrement destination (CMT098
pp.216, 218, 1103 and 1112). The bench checks a further 11 reads
including the 15 sectors of VAXVMSSYS.PAR at BA. It checks that
MTPR R0,TBCK at 5430 sets V in physical mode (MPRCHM.MIC pp.862,
873 and EK-KA750-TD-002 p.2-135), then checks the MATCHC at 5471
through its two PC-relative operands, result registers and flags.
At 5480 the bench checks the six DIVP operands and restart state
before the divisor read (DECIMAL.MIC pp.649–650, 681–682, 956).
For the longer local driver regression set `VMS_READ=1` on the same
mounted run. This includes the DIVISOR checks and retains the normal
timer rate. It allows 600 million cycles for VMS to configure the
controller, find DU0, bring it online and read LBN 26001 hex through
channel 1. It compares all 256 DMA words with the mounted sector.
Set `VMS_DATE=1` to continue through the V4.6 date prompt. This
local test checks the first six responses as above, then 44 further
successful READ completions, matching each requested byte count.
It compares the prompt byte for byte on the console UART. The
public packet tests use synthetic data. No VMS image is in CI.

`VMS_INPUT=1` includes the date regression and sends a fixed test
date through RX. The bench checks the echo, CHME at 7FFEDE8A,
entry to executive mode at 8000FC58 and return to 7FFEDE8E in
user mode with R0 equal to 1. This is an intermediate boot check.

`VMS_BACKUP=1` continues the input test through the Stand-alone
BACKUP V4.6 identification, timestamp, two bells and `$ ` prompt.
It requires 253 successful DU0 READs with exact transfer counts.
It then sends `BACKUP/LOG` without file specifications. VMS uses
REMQHI at 00032974 and 0003297D while processing the command.
The bench checks the echo, the full CLI-W-INSFPRM response and the
second prompt. This local test does not start a copy or write the disk.

`VMS_COPY=1` runs a two-drive regression with the same local media.
The Makefile creates a temporary blank 311200-sector DU1 in its private
build directory. It deletes that directory on exit. DU0 stays read-only.
The bench checks Next Unit discovery and the console echo of
`BACKUP/IMAGE/VERIFY DUA0: DUA1:`, then waits for a successful RCT
write with Compare and an ordinary 32 KiB write response. It compares
64 sectors starting at source LBN 1CF1 with the relocated extent at
destination LBN 267B3 (hexadecimal). These LBNs are specific to the
image above. The regression ends at this checkpoint, before BACKUP
completes its full copy and verification.

A separate local Verilator run used an accelerated idle timer and
let the same command finish. Stand-alone BACKUP V4.6 printed
`%BACKUP-I-PROCDONE` and prompted for another operation. The source
SHA-256 was unchanged. This records the utility's result. There was no
independent comparison of the entire destination. The run started
before the DETERMINE ACCESS PATHS change and still returned MSCP status
0801 for that request. The bounded test above remains the repeatable
normal-clock check.

### Restoring the VMS 4.6 base system

The same distribution image contains an image save set named
`[000000]REQUIRED.;1`. Its header identifies the original VMS046
label. The VMS047 files contain updates for an existing system.
With the distribution on DUA0 and a **blank disposable** 311200-sector
DUA1, the following standalone BACKUP command overwrites DUA1.

```
BACKUP/IMAGE/VERIFY DUA0:[000000]REQUIRED./SAVE_SET DUA1:
```

In a local Verilator run with an accelerated idle timer, BACKUP printed
`%BACKUP-I-STARTVERIFY` and `%BACKUP-I-PROCDONE` without errors.
The resulting volume label is `VAXVMSRL4`. A separate writable copy
booted as DU0 via the original DUABOO.CMD and reached the on-disk
`VAX/VMS Version  KG  15-Jun-1987 10:00` banner. With 2 MiB and the
idle timer accelerated, this copy requested the date and time, echoed
`25-DEC-1989 12:00` over the UART and continued into low virtual
addresses. ASHL at PC 0000C7EC uses a deferred byte displacement
through AP. The arithmetic bench checks OS.WRT1 for deferred
displacements relative to AP and PC at all three widths, plus
autoincrement and autoincrement deferred (CMT098 pp.240,1110–1111).
The accelerated run now reaches DCL startup. A translation miss on
return to supervisor mode previously left SP pointing at the kernel
stack. The REI regression checks that the restored stack pointer
survives a stalled instruction fetch in each outer mode.

With corrected MOVW writeback at a page boundary, SYSINIT can supply
the four-byte SYS0 string for SYS$TOPSYS. Previously STARTUP.COM
replaced the system root with DUA0: and reported image activation
errors. The accelerated RTL simulation reads the SET.EXE and RUNDET.EXE
headers and reaches OPCOM. The UART reports operator _OPA0: initializing
`DUA0:[SYS0.][SYSMGR]OPERATOR.LOG;1`. This local run uses a private
disk copy and the recovered control words with supplemental CRC restart
logic. The public CI tests exercise the relevant instruction paths
independently of VMS.

The V4.6 base kit prints `KG` even after the installer reboots.
The transcript on the distribution image records the change to
`VAX/VMS Version V4.6  6-Jul-1987 17:00` after the mandatory VMSMUP046
update and another reboot. The kit includes `VMSMUP046.A`. Back up the
installed disk first. With the distribution mounted on DUA1, the SYSTEM
account can run `@SYS$UPDATE:VMSINSTAL VMSMUP DUA1:`. This update is
separate from the later V4.7 upgrade.

The local V4.6 installation simulation booted a private copy of the
restored REQUIRED saveset on DUA0: with the VAXVMS047A distribution
read-only on DUA1:. After the two date prompts, the UART supplied
`DUA1:` and answered N to both cluster questions. The split-page
condition-code fix removed the earlier DCL DIRECT and PARMDEL warnings.
The installer restored the library and optional savesets and printed
`%BACKUP-I-STARTVERIFY` for each. At cycle 2,639,403,951 it reached
`Enter new password for account SYSTEM:` at PC 8012944F. The bench
stopped before entering credentials.

That run accelerated timer ticks in the VMS idle loop. It is separate
from the bounded, normal-clock `VMS_COPY` regression above. Completing
installation, rebooting to a login prompt and reproducing these results
on MiSTer remain unverified.

Add `DIVISOR=1` to the mounted `dd-file` run with the additional
control words from pp.682–709, 735, 776–777, 787, 791–799 and 811–813. This checks the packed
3C byte at 54F8, the normalized magnitude in RTEMP8–11 and one
significant digit in R2 on return to 1093. The next check covers
the dividend read at 54F7, the 16-byte stack workspace at 45C4
and quotient setup at 130F. The processor then divides packed 3C
by 3C. The bench verifies the resulting 1C at 54F9, R0–R5, NZVC,
FPD and restored SP on dispatch of INCL at 548D. Include EDIT.MIC
pp.819–824, 836–837 and 841–846 for EDITPC at 5493. The pattern
91 00 moves one digit and ends the edit. The bench checks ASCII 33
at 54F9, R0–R5, NZVC, FPD and SP at 549E. CI exercises the same
pattern with both signs of digits 0–9 on all four byte lanes. Other
patterns and multi-digit edits remain unverified. The local extended run
uses one reconstructed word at 13C0 from RNUM_D_ZLIT0 and SET FLAG0
because that line of the p.791 scan is faint. At 164E the indistinct
ALU field on p.846 is resolved using ANDNOT in the symbolic listing
and parity. FLOAT.MIC pp.421–423
extend the run through CRC at 54A6. SYSBOOT uses instruction bytes
at 549E as an unaligned lookup table. The byte 41 at 54F6 produces
539288F9 in R0. CI compares 36 byte streams with a bit-serial
reference and checks that index zero bypasses the table.

The CRC fault tests enter the pack path at 0FC3 for a stream fetch
and both table reads. They restore R0 through R3 in a reset CPU and
use REI to resume with the already consumed input overwritten.
The CRC restart sequence is **independent microcode**. The two scan
pages after FLOAT.MIC p.423 contain unrelated CHAR.MIC listings.
The replacement follows the algorithm on p.420 in the slots identified
by the location index on pp.1401, 1403 and 1404. The exact original
control words remain unknown. CI includes these nine words. To use them
with a separate local transcription, generate a new file and retain the
original separately. The ROM builder rejects duplicate addresses.

```sh
python3 -B tests/control_image.py --crc-restart > build/crc-restart.rows
cat "$TRANSCRIPTION" build/crc-restart.rows > build/with-crc.rows
python3 tools/cmt098.py build/with-crc.rows > build/with-crc.hex
```

For the subsequent MOVD and MOVF checks, include
pp.262–264, 291, 1114–1115, 1118–1119 and 1121. The CPU expands
short literal zero to floating 0.5 (4000 in the first word) at 54B4
and 54BD. CI checks all 64 short literals for each instruction
with register destinations. This exercises the CPU shifter only.
See the FP750 section above for separate arithmetic coverage.
CMT098's location index (pp.1401–1402) places MS.NOP at 0300
(line 20914, p.506) and the FD entry at 03C0 (line 39205, p.964).
Older local scans with NOP at 03C0 must be corrected before adding FD.

MISQUE.MIC pp.506,536,538 sends BPT to SCBB+2C and XFC to SCBB+14.
IANDE.MIC pp.951,953,971–972 sends reserved single-byte slots and FE/FF
directly to SCBB+10. CI checks the PC and PSL on the stack and execution
of a HALT at the handler. Before the implicit SP fix, VMS executed
FF FE C4 03 at 8000FDD4 and vectored to 8013F1A0. The old fault path
reinitialized the UDA with ring 3DD24 and read 12 KiB of bugcheck code
from LBN 246 (hex). A local run compared all bytes at physical 1ABA78.
The normal boot regression checks the argument list that avoids this
failure.

Without WCS, FD dispatches to the reserved instruction handler
(SCBB+10). The disk test checks that SYSBOOT catches MOVG and
MOVH at 54C6 and 54D0 and returns from both via REI with SP restored.
Include pp.915, 951, 953, 964 and 966–969. CI covers all 256 second
bytes through fault entry, interrupt-stack REI and invalid PSL checks.
Interrupt restart coverage is incomplete. Include
pp.1094 and 1111 for indexed MOVAB and deferred ADDL3 through 6C8A.
With INTLOG.MIC pp.231–232, the disk test checks DIVL3 R5,R2,R3 at
5FF4. With CMT098 pp.1096–1097 and 1111 it also verifies the indexed
deferred BISL3 at 60EF against the destination in simulated DDR3.
The arithmetic bench checks indexed BIS3 at three widths across nine
base specifiers.

MPRCHM.MIC pp.858–859, 862–864, 872 and 874 extend this to the
system and P0 page registers, TBIA and the jump to relocated code at
001908A0. The disk test checks both halves of the translation buffer
in row order. PHB section 2.1.2 (EK-GA750-RM-001 p.262) clears STEPC
on IRD1 and IRD1TST. Without this, a preceding MTPR leaves two in
STEPC and the following TBIA misses process rows 68 through 127.
The arithmetic bench seeds both groups with valid entries to detect
that failure and tests all six page register writes. Reserved operand
recovery and AST/PME side effects remain open.

MPRCHM.MIC pp.862,872 and MM.MIC pp.982,984,986–990,993–1000
take the disk run through MAPEN at 001908A4 and JMP to 80024EAD.
The processor walks the P0 and system tables using the XB and data
microtrap handlers. The disk test checks the new stack pointer, the
store to 800029A0 in simulated DDR3 and the updated system PTE.
After JSB it checks 16 indexed INSV iterations from 80141008, a split
MOVL to 80025DE9 and POPR at 80024A4B. The disk test then reaches
80025182. The local test verifies every serial byte of the SYSBOOT
banner, including padding. The disk named VAXVMS047A.dsk reports
`VAX/VMS Version V4.6  6-Jul-1987 17:00` at this stage. The banner
alone does not identify the installed update level or prove a full boot.

After the banner the local disk bench checks the BISL3 write to
801EF314, MTPR TBIS for 801C8A00, indexed CLRW, the first link and
AOBLSS count in the memory scan, then CLRL and a second TBIS on a
resident translation. It follows SOBGTR and INCW through 80025DFC.
MPRCHM.MIC pp.862,872 load VA from Q, write zero through the normal
TB port and flush XB. The CI test seeds both groups and checks all
512 entries after invalidating two addresses with the same index.
MOVAL then reads a four-byte displacement starting at 80025DFF.
MM.MIC pp.981–982,985 probe PC and PC+4, refill the second page
and retry the operand fetch. The disk bench verifies the saved VA
and MDR, displacement bytes and MOVAL destination through 80025259.

The boot then executes 98 INSQUE instructions. The disk bench checks
all 392 ordered link writes and the first REMQUE unlink and result.
MISQUE.MIC pp.518–521,537 gives the queue entry points and condition
codes. MM.MIC pp.1003–1005,1008 supplies the longword write probes.
The synthetic queue test also checks a denied successor before link
updates, stopping at the access violation path before fault delivery.

INSQHI, INSQTI, REMQHI and REMQTI use relative links and the low bit
of the header as a software interlock (MISQUE.MIC pp.522–534,536–537,
700 and MM.MIC pp.1001–1002). The interlock bench checks the hardware
read-lock and write-unlock pairs on the header, forward and backward
links, register and memory removal results, condition codes and FPD.
It exercises empty, busy, one-entry and two-entry queues. A misaligned
header or an entry or destination equal to the header must reach the
reserved operand path before any lock or store. These tests use the
base control store in physical memory. They do not test concurrent
access by another bus master or recovery after a fault while locked.

The intervening code reads IPL and CADR (MPRCHM.MIC pp.876–882)
and copies an absolute quadword (p.1116). MOVC5 takes the address of
an inline byte via OS.ADD (pp.1105–1106). The disk run checks the PCS
overlay at 28CE loaded from TU58, while CI exercises the base path.
BICL3 at 8002575B reads an indexed deferred second operand via
OS.RED 010D (p.1092). The disk bench checks the translated source,
mask result and following CVTLW write to 8014EAFC. INTLOG.MIC
pp.209,249 uses a sign-extension XOR for CVTLB, CVTLW and CVTWB
overflow. The synthetic bench checks signed boundaries and writes
to registers and memory. Integer overflow trap delivery remains open.
VMS writes zero to NICR (IPR 19) at 801418A1. The disk bench checks
the split write and preservation of SPICR before reaching 801418AB,
where VMS requests ICCS transfer and run (11 hex). The CPU takes
BUT service one microcycle after IRD1, inhibits the first instruction
cycle and enters 0014. IANDE.MIC pp.954–955 rewinds PC, services
the transfer and reissues IRD1. SPICR holds the high count plus one.
MPRCHM.MIC pp.866,877,880 implements ICCS writes and ICCS/ICR reads.
CI exercises an interrupted INCL, single steps across a low-half
carry and a full overflow, and reads back both registers. The interval
interrupt at 003B takes priority over the console and software requests
(KA750 TD pp.309,326,329 and IANDE.MIC pp.909,935). CI masks it at
IPL 18, lowers IPL to 7, checks the SCBB+C0 interrupt frame on the
ISP, acknowledges ICCS and resumes the interrupted INCL via REI. Arbitration
between multiple UNIBUS devices and mid-instruction service remain open.

The disk regression counts 20,000 SOBGTR iterations and checks the
elapsed microseconds against the simulated clock. VMS stops the
timer and divides the inline dividend 60000 by the measured count.
DIV2 and DIV3 select the dividend addressing mode on LOD INC BRA after
IRDX (INTLOG.MIC pp.231–232). The arithmetic bench puts the destination
at the start of a fresh XB word for byte, word and longword inline
divisors, including BACKUP’s DIVL2 #4096,R0. The disk bench checks the quotient
at 80002C54. During adapter discovery VMS reads F30000, clears
496 MAP entries and links a UI750 record at 80000ED0. The bench
checks that R7 points to that record at 801417F4. It then checks
both stores of MOVQ #1,-(SP). At 8000D467 EDIV divides the quadword
at 801C83C4 by ten, writes the quotient over the low longword and
returns the remainder in R3. The unit number is zero. The regression
checks the write address, divisor, result, flags and fall-through.
At 8000A060 VMS issues MTPR R4,SIRR with R4=8. IPL 31 masks
the request. The disk regression verifies SISR=0100 and priority 8,
then checks that both console interrupt enables are set at 8014291A.

SIRR updates SISR and the highest pending level through MPRCHM.MIC
pp.860,865–866. CI tests replacement, new higher and lower levels,
duplicates, zero and MFPR SISR. KA750 TD pp.2-58,2-60 and GA750 p.161
describe BUT service and priority. At an instruction boundary the CPU
inhibits the first microinstruction if an eligible request wins. The
software vector at 0038 calculates SCBB+80+4*level and removes only
the winning bit. The console vector at 0039 gives RX priority and
acknowledges TX via CRAR 3 (IANDE.MIC pp.909–910,918–919,939–940).
CI follows each path to 0EEE. For a software interrupt taken on
the interrupt stack, it also checks the physical vector fetch, saved
PC and PSL, handler entry at IPL 8, REI and a single execution of
the interrupted INCL. The lower level 3 request stays pending.
Stack switching and full device interrupt delivery remain open.

VMS subsequently uses absolute BBC (OS.VADD, p.1108) at 80142880.
The TSTW at 801428C6 reads the UDA IP register after VMS has cleared
all 496 UI750 MAP entries. The controller still has VMB's ring base.
The disk test checks one rejected descriptor read at UNIBUS 3DD8A,
no RAM ownership and SA=8006. DEC specifies IP polling and ring read
failure in the [UNIBUS Port Description](https://bitsavers.trailing-edge.com/pdf/dec/disc/uda50/AA-L621A-TK_UnibusPortDescription_1982.pdf#page=24)
(scan pp.23–24,29). This verifies the model's response to the probe.
VMS resets the controller and requests A4FF during initialization.
The driver receives three BR5 grants through SCBB+3FC, sets up
16 command and 16 response slots at UNIBUS 3CDD8, and writes GO.
The disk test checks the initial read and all 66 clear writes via
the UBI map, then follows MOVQ at 80149AA0 across VA 80002DFE.
The second page requires a PTE update at physical 001FC25C.

TXDB function 0F02 requests a boot. MPRCHM.MIC p.869 clears RNUM at
0E33 and enters BO.BOOT.CLR.FLAGS at 0823 (INIT.MIC p.135), which
clears R5 before BO.BOOT selects microverify. The board regression
deposits the instruction in RAM and uses START, with no external reset.
It checks the DD copy, UNIBUS mappings, stack and boot flags.

At 80142B58 VMS writes 0F03 and later 0F04 to TXDB. MPRCHM.MIC
pp.861,869–870 treats the former as a no-op. The latter writes zero
to TU58 register 3 to clear cold start. Neither prints a character.
The disk test checks the cold bit and the MOVPSL stack write of
041F0004 at 801C83FC (MISQUE.MIC p.516). VMS then loads the process
control block base register from 18(R4) at 8000A717. The test checks
PCBB=001A5640. LDPCTX at 8000A71B reads the physical PCB, switches
from ISP to KSP and pushes the saved PSL and PC at 80000EBC and
80000EB8. PRLDSV.MIC pp.898–901,905 loads the P0LR validation mask
in the same cycle as the physical P0BR read. Both operations must
execute. REI resumes at 8001ECE2 with IPL zero. The pending level 8
request then vectors through SCBB+A0 to 8000A094 on the interrupt
stack (IANDE.MIC pp.914–915,968–969). The synthetic test checks both
stack paths, all 14 restored registers, page registers, AST level,
reserved P0LR/P1LR bits and the two frame writes.

Later, SVPCTX at 8000B6A1 saves the running process in PCB 001A5640
and switches to the interrupt stack (PRLDSV.MIC pp.902–905). The
synthetic tests cover kernel and interrupt stack entry and the IPL
floor of 1. The local disk regression checks the saved frame, the
change to PCB 00188678 and the return through LDPCTX and REI to
8000B06C.

The new process attempts CVTBL #4,(R5) at 80020D3D. Its destination
7FFE6000 has PTE 68000000 at 801D10C0. MM.MIC pp.984,986,988
returns translation not valid (TNV) with write bit 2 set. IANDE.MIC
pp.912–917,946,958,962–963 rolls back and vectors via SCBB+24 hex.
The disk test checks the restart PC, fault address and error code on
the kernel stack and entry at 80005CAC. Public CI uses a mapped MOVL
to check all four stack writes, including PSL, and verifies that the
invalid mapping causes neither a dirty-bit update nor a data write.
This covers a same-mode kernel fault with an empty rollback stack.

The handler tests a longword with BLBS (R5)[R1] (CONTRL.MIC p.466,
OS.RED pp.1092–1095). The disk run then retries CVTBL. INSQUE at
80020DAF faults while probing the new entry at 7FFE6604. MM.MIC
pp.1003,1008 restores the predecessor in MDR before taking the fault.
The queue bench checks the saved VA, PC and error code and rejects
any write before this fault. VMS services it and retries the insertion.

A later MOVC5 at 80020F9C crosses a missing destination page while
copying aligned longwords. IANDE.MIC pp.959–962 returns to the write
microinstruction plus four. CHAR.MIC pp.566,601–605,622–623 backs up
the source PC, packs the remaining count and flags in R4 and the
length difference in R2, then resumes through the FPD dispatch after
REI. The disk regression checks saved PSL 08020009 and the retry at
7FFD6E00. The string bench injects the fault return, resets the CPU,
clears temporary storage and restores R0–R5. It changes a previously
copied source word to check for replay. Backward and unaligned fault
restarts and other string instructions still need verification.

EK-GA750-RM-001 p.37 and KA750 TD fig.2-61 define ADK saved mode
(MEMSCAR 1). BUS<2:1> distinguishes a normal read from a modify
read. The read intent survives the page-table walk. MM.MIC pp.982–983,
997 and IANDE.MIC pp.944–946 select the translation or access fault.
CI faults MOVL and ADDL2 on the same missing page, checking the
second walk on modify, error codes 0 and 4 and the absence of PTE
or operand writes. A P0 length violation instead stacks codes 1 and 5.
Reserved VA FFFFFFF0 takes the access violation return without a PTE
read (MM.MIC pp.984,987,996). CI checks the saved address, fault
code, vector and suppressed writes for read, write and modify access.
The local disk test reaches TSTB at VA 7FFDD7E9. A later PUSHAL
at 8001FBFB faults at 7FFE95FC. SPA §2.4.2.1 (EK-GA750-RM-001 p.310)
records the RAM-R address on PUSH, so the implicit stack decrement
backs up R14 even with a PC-relative source (CMT098 pp.212,958).
REI restores ESP 7FFE9600 and the retry stores 8001FBBF at 7FFE95FC.
CALLG at 80009407 then loads AP 7FFE9690 from the original argument
list. Using the specifier register instead shifted the arguments by
four bytes and provoked an access violation comparing through a null AP.

The interval interrupt through physical 001FB6C0 enters 8000A0C8 at
IPL 18. Before SVPCTX the SKPC at 801441AB skips two zero bytes and
leaves R0 zero, R1 at 801BBB3C and Z set. The idle process executes
BRB -2 at 80008B1F. The next interval interrupt enters the clock
handler again. VMS acknowledges ICCS and the scheduler restores the
idle process from PCB 001A53A0. This milestone precedes a login prompt.

The VMS interrupt path executes indexed SUBW2 at 8000D21F. It returns
to kernel mode before CVTLF R7,R7 at 8001ED04. The CPU uses OS.RED,
OS.WRT2 and FP.CVTLF (CMT098 pp.275–277,290,427). The rotator aligns
the fraction and FPACK places it across the two VAX words (KA750 TD
fig.2-98). CI checks half-ULP rounding in both directions, carry into
the exponent, register and memory results and both signed limits.
This is the base CPU path with the optional accelerator absent.

CVTBF, CVTWF, CVTBD, CVTWD and CVTLD use FP.CVT.BWL.FD
(CMT098 pp.276–277,290–291,426–428). TEMP2 receives the sign-extended
source before OS.WRT1 changes the operand width. D-floating conversion
preserves the low fraction in MDR and writes the second longword through
FP.WRITE.SEC. Tests cover register and memory combinations, including
both signs of 16777217, which is exact in D and needs rounding in F.

The D conversion tests invalidate XB just before OS.QRED2 dispatches
at 04E4 (CMT098 p.1118). The processor waits for the destination
specifier at LOD.INC. All four D-to-integer conversions have both
register and memory cases with a stale byte in the buffer.

CVTFB/W/L and CVTDB/W/L truncate towards zero. CVTRFL and CVTRDL
double the discarded fraction and add the resulting carry to the
magnitude before applying the sign (CMT098 pp.279–285,296,305,322,
362–366,426–427). D-floating fetches the destination after checking
the source. Tests exercise both register and memory operands, half
ties, dirty zero, reserved operands, preservation of upper register
bytes, signed boundaries and NZVC on overflow. Integer overflow traps
with IV enabled remain unverified.

ADDF2, ADDF3, SUBF2 and SUBF3 share the F-floating alignment and
normalization routines (FLOAT.MIC pp.290–309,429–430). SUBF checks
zero and reserved operands after flipping the sign of the first operand.
Tests exercise register and register-deferred operands, both exponent
orders, cancellation, rounding across an exponent boundary, and NZVC.
Reserved operands, overflow and enabled underflow are checked at fault
entry, before any destination write. Disabled underflow returns zero.

MULF2 and MULF3 share the integer MULFAST datapath. The loop flag
selects the setup cycle even when STEPC was loaded before the loop
(KA750 TD pp.267–268, FLOAT.MIC pp.311–314). For nonzero operands
the CPU executes one setup and 13 pairs of multiply iterations. Tests
check this count, signs, rounding, both zero paths and fault entry.

DIVF2 and DIVF3 execute the DIVFAST loop using a separate setup
cycle and a longword quotient (KA750 TD pp.272–275, FLOAT.MIC p.316).
The tests check both operand forms, quotient rounding, zero divisors,
reserved operands, range faults and the disabled-underflow result.

CVTDF uses GETFPF (KA750 TD fig.2-97) and FPACK to round the
D-floating operand to F (CMT098 pp.287–288,384,426). The register
and memory tests check both sides of half an ULP, negative values,
carry into the exponent and dirty zero. Reserved operands and overflow
enter the handlers at SCBB+18 and SCBB+34 respectively. Tests verify
the unchanged destination, saved PC and PSL, and arithmetic fault
code 8 on overflow (IANDE.MIC pp.948,952–953).

At 8001ED9B, CALLG enters the VMS system service routine at 80000680
with mask 0FFC. PCALL.MIC p.489 line 20187 copies R[TEMP4] into
M[TEMP5]. The earlier transcription selected a different ALU function
despite passing parity. The CALLS regression checks all four IV/DV
settings and the disk run verifies the mask at the final branch.
The CALLG and CALLS tests also enter and return at all four stack
alignments (PCALL.MIC pp.488,496–497,502). They check the two high
bits of the saved mask, the argument pointer, preservation of adjacent
bytes on a split argument count write, and the final SP after RET.

CHMK #0050 follows at 80000682. MPRCHM.MIC pp.885–888 uses the
target mode for write probes at KSP−1 and KSP−12 before changing
PSL (MM.MIC p.1006). The disk test checks the saved PC 80000686,
service code, SCBB+40 dispatch to 8000FE08 and the handler's first
load into R0. CHME, CHMS and CHMU use the same word operand.
The requested mode selects the SCB vector. The more privileged of
the current and requested modes selects the stack and probes.
CI checks all 16 combinations, including signed service codes,
frame order, probe addresses and previous mode. A CHME test starts
in user mode with an executive stack translation missing. MM.MIC
pp.1006–1008 saves the PSL, refills in executive mode, then restores
the original PSL before completing the frame. Probe faults and
interrupt-stack halts remain unverified.

The disk run reaches RET at 8002141C. PCALL.MIC pp.489,498,503 first
probes 7FFE7E18 and counts the six saved registers before probing
7FFE7E00. The second miss stacks the original RET address. The run
checks the executive SP at 7FFE9E00, CHME service 3 through vector
8000FC58 and MOVZWL storing 4 to 7FFE6000 via @(SP)+. The synthetic
RET test injects a miss after the maximum probe and checks a ten-register
frame through restoration and argument removal.

IANDE.MIC pp.914,968–969 saves the outgoing stack and reloads the
stack selected by the restored PSL. The CPU tests interrupt executive,
supervisor and user code and check the frame, return PC and SP. A
separate REI test checks stack changes and preservation of inactive
stack pointers. INTLOG.MIC p.210 and the write specifiers on pp.1110–1111
cover widening conversions. Tests include MOVZWL through @(SP)+ and
indexed absolute longword destinations for MOVZBL, MOVZWL, CVTBL and CVTWL.

The handler executes PROBER #0,FP,(AP) at 8000FE27. The disk
regression checks the translation miss at 8001EB63, the last byte at
8001EB7A and the restored status. PRLDSV.MIC pp.893–897,906 selects
the less privileged of the previous mode and the low two operand bits.
The gate-array manual (EK-GA750-RM-001, PDF p.106) specifies that
CCOP2 preserves carry. CI exercises both PROBER and PROBEW with
resident pages, plus PROBER with a page table walk. It checks denial
at either endpoint, including read-only memory. Invalid-page faults
and restart remain unverified. The disk run continues through a
PUSHR stack translation miss (p.511) to the length check just before
MOVTUC at 80019600.

At 80019600 the kernel executes MOVTUC on a 15-byte logical name.
The disk regression checks each translated byte of `LNM$DIRECTORIES`
and the destination pointer. On a restored system disk the translation
table itself can fault. The restarted MOVTUC and MOVTC must unpack
R0–R5 through 0328 (CHAR.MIC pp.604–607,623–624). The saved R0
can now contain a table address, so decoding the operands again can
direct a write into the table. The REI tests verify both the destination
bytes and the unchanged translation table.
CHAR.MIC pp.549,573–575,624 uses PC
for table lookup and restores it after translation. CI also tests
zero lengths, truncation and translated escape bytes. An escape sets
V and leaves the matching byte unconsumed in the source.

MOVTC (pp.546,559–560,568,573–575,623) uses the same table but
continues through a translated fill byte. Its backward loop restores
the source PC from TEMP13 and writes through TEMP4. Tests cover
overlap in both directions, in-place translation, fill and truncation,
including zero lengths. Fault restart for both instructions remains
unverified.

CI checks PCBB alignment, kernel-only access and readback
(MPRCHM.MIC pp.860,864,876).

The TOK component follows GA750 pp.343–346 and KA750 TD fig.2-111.
Only the low 16 bits of the two counts reside on TOK. MPRCHM.MIC
pp.860,867 accesses the other halves in R[SPNICR.SPICR]. Set
`CLOCKS_PER_US` to match the FPGA clock (default 50 for 50 MHz).
The testbench drives the 1 MHz enable directly and checks status,
step, overflow, service, reload and interrupt requests. The model
initializes both data registers to zero on reset and gives a new
carry priority over a simultaneous software acknowledgement.

On POPR the initial SP+59 probe hits an inaccessible page.
CMT098 pp.512–515,986,1009 count the actual register mask, then probe
SP+2 for a single register. The check verifies that address, R1 and SP.
During the physical PTE read speculative XB fetches must stay suspended
even when a software probe entered the routine without a microtrap.

The independent mapping bench uses different instruction and data
frames with delayed memory responses. It checks the physical address
sequence, nested microstack returns, M-bit writeback and MOVL retry.
Access controls follow EK-GA750-RM-001 ACV table 3 and the probe
and PTE check vectors in EK-KA750-TD-002 pp.2-135–136. Mapped XB
requests are issued on demand. A MOVL immediate straddles two
noncontiguous physical pages in the MSRC XB miss test.
The following MOVL starts at 800013FF. MM.MIC p.975 issues
READ.NOTRAP, advances VA by four and issues READ.SECOND. The second
page requires a separate translation. CI checks that a nested PTE
read preserves the first byte and that both physical reads occur
exactly once. On an invalid second page or length violation, 03FD
or 03FF clears STACK FLAG and rolls VA back to 800013FF (p.983).
The exception frame uses the failing address 80001403 saved in MM.TEMP3
(p.962). POPR tests also check that an exact probe into an invalid or
inaccessible page faults before either register changes (p.513).
The VMS disk test reads 8001E881 at 8001EBFF.
VMS then writes P0 page zero at 80021804. MM.MIC pp.988–992
probes the system page containing the process PTE. When the system
page is modified, the loaded PCS path at 2A4C uses BUS 0E to update
the process PTE from B0000C43 to B4000C43. Otherwise the CPU computes
its physical address and updates it directly, leaving the system PTE
clean. CI checks both cases with a read-only system page. The disk
run checks the M-bit write and TB fill, followed by MOVB and ROTL
through an indexed stack pointer in P0 code at 0D17 and 0D30
(OS.WRT1/2 pp.1097–1099,1113). Speculative mapped prefetch,
successful P1 writes and full VM exception recovery remain open.
The mapping tests exercise read, write and modify faults one page below
P1LR (MM.MIC p.997). For invalid and inaccessible opcode pages, they
also check that the fault frame saves the new PC after a JMP, even
when the first IRD1 at that address traps (KA750 TD scan p.173).

VFIELD.MIC pp.440,443–445 rotates the field sign bit to bit 31
and loads the position latch with the negated width for the final
arithmetic right shift. The disk test checks that EXTV #9,#22,R2,R3
produces FFFFFF6F at 80007253, then checks the indexed source and
result of INSV at 800058B6. CI covers both signs, zero, a single bit
and fields spanning two registers or memory words. Zero-width and
32-bit field handling remain open.

The CI decimal bench checks all three length fields, every alignment,
the six packed sign codes, shifting across longword boundaries, leading
zeros and the zero-divisor return to the decimal trap entry. See
EK-KA750-TD-002 Figs. 2-101 and 2-115 for BCDSWP and ALUS_DSDZ.
The eight-digit decimal adder uses the carry order in section 2.6.5.2.
CI compares it with integer arithmetic and runs 360 complete signed
single-digit divisions through the microcode loop, including zero and
nonzero remainders. General multi-digit quotient generation, mapped
probes, VMS startup and installation remain open.
Addresses and block numbers are hex. Without
DISK it checks the no-volume ONLINE status. The image stays local.
Public CI uses generated sector data, independent of DEC media.

The driver uses group-one MFPR for the page table registers, register
INSV, MOVQ and address operands including deferred displacement and
autoincrement/decrement (CMT098 pp.448–451, 856, 875, 1105–1108,
1112 and 1117). The arithmetic tests cover all six page table registers
and insertions crossing into a second register. The directory path also
uses MCOM (CMT098 p.210), ASHQ (pp.240–244), and MOVQ
with a register-deferred destination. The ASHQ tests check -(SP) and
(SP)+ and 8(SP) destinations for every count from −128 through +127,
including write order, SP updates and NZVC. Counts below −63 exercise
the corrective low-word store on CMT098 page 242. CMPC5 shares MOVC5 operand fetch
and the CMPC3 comparison loop (CHAR.MIC pp.546–548, 578, 584–589).
The recovered paths cover equal lengths, mismatches within the
common prefix and padding on either side, including byte retries
after a longword mismatch. CMPC5 also resumes through CS.CMP.UNPACK
after a fault on a longword read following a single byte comparison
(CHAR.MIC pp.608–614). SCANC and SPANC (CHAR.MIC pp.550–551,
590–592) use the unsigned source byte to index the table. Tests check
each table lookup, register and memory masks, first and last stops,
zero and exhausted lengths, R0–R3, NZVC and FPD. Eight more cases
inject exception entry before a source byte or during the corresponding
table read. CHAR.MIC pp.614–615 uses FLAG2 to undo the source PC
increment only for the latter. REI restores the scan from R0–R3
and the test checks all subsequent table addresses.

MATCHC (CHAR.MIC pp.553–555, 578,
594 and 596–600) uses the shared search and comparison loops. Public
tests exercise empty and unequal lengths, overlapping candidates and
all four byte alignments. The restart cases inject the bus exception
entry during the initial pattern read, the source scan and two stages
of comparison (CHAR.MIC pp.609–613,616–620). They check the packed
R0–R3 state, discard temporary registers and execute REI with FPD set
at a relocated instruction. The tests also cover an indexed MOVC3 destination and XOR2/3
for all three integer widths (INTLOG.MIC p.219).


### TU58 transport

The CPU register interface connects to a single read-only drive on unit
zero. The byte window is 256 KiB. A request completes on ready, and
BREAK or removal cancels it. The controller follows chapter 3 of the
[DEC TU58 User Guide](https://www.filibeto.org/dec/hardware/EK-0TU58-UG-003.pdf#page=26)
for raw bootstrap, RSP reads, MRSP byte handshaking, flow control and
end-around checksums. Normal addressing uses 512-byte blocks. Special
addressing uses 128-byte records. The system models one shift register in each
direction. Each byte takes TAPE_FRAME_CLOCKS cycles (default 13020,
approximately ten bits at 38400 baud with a 50 MHz clock). This is a
configurable timing assumption. The bench uses 160 cycles. The delay
lets DD drain stale input before the drive's CONTINUE arrives. Individual
bits and tape motion are abstracted. The error summary models only the general error
bit. Writes report write protection. Drive diagnostics are unimplemented.

Run `make transport` with synthetic data or
`make transport TAPE=/path/to/CON03.TAP` for an exact-size local image.
The test drives TRAR and WBUS, checks both bootstrap sequences, reads
every byte, and exercises removal during a read, recovery with BREAK,
checksums, end of media and flow control. It does not execute the
cartridge's VAX instructions. CI uses generated data only.

### MiSTer virtual drive

The system exposes one sector port following the
[MiSTer template hps_io interface](https://github.com/MiSTer-devel/Template_MiSTer/blob/d6324f2/sys/hps_io.sv)
with WIDE=0 and BLKSZ=2. The board wrapper connects drive zero to
the cartridge and ties its write request and write data to zero.
Drives one and two use the shared disk buffer with separate ACKs.
Drive three connects DBA0 through its own [RH750 buffer and map](mister/README.md#rh750-and-dba0).

Only one 512-byte sector is buffered. The adapter checks the entire
64-bit size, drains an outstanding ACK on replacement and rejects
incomplete or out-of-order sectors. Mount and eject do not reset the
processor. The sector test models hps_io signals. Actual HPS operation
still requires a board test.

### DD entry arithmetic

CMT098 scan pp.215, 217, 245 and 255 supply the two- and three-operand
integer add/subtract flows. The byte, word and longword variants support
register destinations, excluding PC. Two-operand forms also support
selected memory modify modes (OS.MOD, pp.1102–1103). ADWC uses the
previous carry for the store and flag update on p.214. The arithmetic fixture
uses delayed instruction fetches, immediate and register operands and
checks N, Z, V and C against widened arithmetic in 144 boundary cases.
Overflow traps and three-operand memory destinations are still open.

The TU58 entries in SIMH's [older KA750 ROM](https://github.com/simh/simh/blob/master/VAX/ka750_old.bin)
and [newer KA750 ROM](https://github.com/simh/simh/blob/master/VAX/ka750_new.bin)
start with ADDL2 #256,SP and SUBL3 #512,SP,R7 respectively.
The serial test deposits short excerpts from the newer image, sets SP to
0200 and starts at FA02. CMT098 p.140 line 5590 points SP at the
second good page. With RAM starting at zero this gives R7=0, the file
buffer at 0200 and the directory at F600. Using the ROM address for SP
would cause the first file read to overwrite the executing routine. The CPU saves R0–R5, calls the common routine
at FD03 and prints `@` through the console TXDB register. It branches
back to FA20, pulses TU58 BREAK, clears R2 and calls FA6C. The checksum
ADDW2 updates the upper word at FA6A. ADWC modifies the longword
spanning FA6A–FA6D and BSBB calls the transmit-status routine.
The ROM polls CSTS, sends 00 00 04 04 10, drains CSRD and polls CSRS
until the drive returns 10. Both tests check the exact exchange.
CMPL and BEQL bypass the failure HALT. BLBS selects the return via
FA5D. The ROM pushes two constants, computes F600 with MOVAB and
builds a two-argument list at 01D0. CALLG enters the subroutine at
FDEA, which requests 512 bytes from TU58 unit zero, block 6. The bench
checks both 14-byte commands, the saved frame including return PC FD2F,
the completion status and every byte stored at F600. POPR restores
R1, R2, R4 and R5. RET returns to FD2F, where the ROM checks R0,
increments the block number in memory and advances the buffer by 512.
The second read transfers block 7 to F800 and returns to FD43. CI
preloads the read routine, substitutes HALT at FD43 and examines R7 (0),
SP (01D0) and the first saved return PC (FA0F at 01E4). Separate BSBB
and BSBW tests (CMT098 pp.476–478) cover forward and backward displacements
and unchanged condition codes. The arithmetic bench exercises BRW in both
directions (CMT098 pp.459–460), MOVZBL deferred and MOVZWL with a byte
displacement as used by the directory search.

For the unmodified 1024-byte ROM, run
`make dd-rom BOOT_ROM=/path/to/ka750_new.bin INIT_ROWS=/path/to/listing.rows`.
Optionally add `TAPE=/path/to/CON03.TAP` to supply the requested sectors
from a local 256 KiB image. Otherwise the bench generates a test pattern.
This test preloads the image in simulated DDR3, starts it through the
serial console and checks the saved PCs, registers, BREAK, checksum
stores and R2 (10) at FA38. At FD43 the bench checks the restored AP, FP and SP
and all 1024 transferred bytes. The separate MiSTer test uses the console B command to copy the ROM.

For the full CON03 transfer, use Verilator with local inputs.

```sh
make dd-file BOOT_ROM=/path/to/ka750_new.bin INIT_ROWS=/path/to/listing.rows TAPE=/path/to/CON03.TAP
```

This extends the serial startup test through the second directory segment
(blocks 8 and 9). It checks the guest's PCSLOD.EXE lookup, all 39 reads
starting at block 174, every byte at 0200–4FFF, JMP (R5), the loader's
BRW to 06C8 and the first filename and buffer address on the stack.
PCSLOD uses JSB (CMT098 p.479) to call the ROM reader. The bench
checks the repeated directory reads and all 11,264 bytes of PCS750.BIN
(blocks 152–173) loaded at 08EE. At 4CEE it follows the setup of
IPL, RXCS and TXCS and the SCBB read. It checks that BISL3 stores
the machine-check vector 4DC5 at address 3 (SCBB is −1 on power-up,
CMT098 p.146). The loader writes AAAAA to F08000 and reads it back.
The test checks both serial messages, all 8192 flag bits and every
80-bit row against the original packed file.

The L0008-YA programming interface follows MP01390 PCS05–07 and
PCS13–18. Full longword accesses bypass main RAM and cache. Writing
one to F0C000 selects the flag array at F00000. Writing zero restores
access to the four 20-bit slices per row at F08000. PCSLOD saves the
first slice until the end, when it also sets bit 20 to enable patches.
The separate PCS bench uses synthetic patterns across the whole array.
The CMI port captures all four slices and the selector on the same edge.
Selecting the result after the read lets Quartus implement both CMI
readback and simultaneous sequencer lookup in block RAM. The bench
changes the CMI address during acknowledgement to check this timing.
MP01390 PCS01 and PCS13 show the active-low patch flag qualifying
the following NEXT address. The sequencer selects a row by the low ten
bits and inverts NEXT bits 13–6 per PCS18 before parity checking.
The control bench exercises redirects, explicit PCS addresses 2800–2BFF,
stalls, trap priority and return to CCS with synthetic data.

The base manual (KA750 TD pp.111,115,126) describes a 13-bit stack
and a six-bit offset with no carry into bit six. To model PCS retries,
the RTL saves a separate bank bit per stack entry. The exact board
storage for this bit has not been verified. In the disk regression
the timer handler leaves the translation resident for the BBSSI at
80005AEF. The test checks the lock and unlock of 8000276C and the
following BBCC. A later BBSSI on 80002BB0 takes a translation miss
with PC 8000AE05. The test checks that the refill returns to PCS
2B33, then verifies the locked read and full-word writeback. Returning
to CCS 0B33 would run a string routine.

After PCSLOD returns, the ROM reinitializes TU58 and reads block zero.
The local CON03 test verifies all 11,776 bytes of blocks 10–32 and the
JMP @(SP)+ handoff to C000. The bootstrap then fills all 128 vectors
with C895 and sets SCBB to EE00. Its first CALLS enters C05E with a 64-byte
stack frame including the argument count. The test follows the BBC at
C0AC, indexed BITL at C0EB and BBCS at C0F7, checking bit 15 at C9D8
when the branch reaches C110. Later it checks the stack before and
after the two-argument CALLS at E530, then follows the CASEB at E5EE
to E6FB. It checks the stack value pushed by 2(R1)[R8] and reaches
E5A5 through the deferred BBS at E58B. CMPC3 at E5A9 returns to E5AE
and the mismatch path branches to E850. The test checks MULL2 at E855,
then follows PC-relative EXTZV, indexed CMPB, register BBCC and the
indexed CALLG at E795 to C2EF. The next CALLG reaches C282,
where FFS selects a bit from C9D8. The test checks that BBCC clears it
before CASEB reaches C813. The following MOVQ copies eight bytes
from CA1C to C9F8. CALLS and BRW then reach C6FA. The regression checks CLRQ on
the stack and reaches D905 after MOVQ @4(AP),R5. ADDW3 at D999 stores
through (R4)+. The bootstrap rereads directory blocks 6–9, opens
DUABOO.CMD at TU58 block 272 and clears the low seven bits at C9D8
with INSV. The test verifies the UDA/MSCP boot parameters in the
register save area at F580 and again after the console executes START 200.
It checks all 159 reads, 513 bytes of serial echo and every byte of
VMB.EXE (57 blocks starting at 215, 29,184 bytes loaded at 0200).
VMB sets SCBB to 7400 and reads SID at 3C17. The test requires a
committed PCS redirect to 2BF6 and R8 = 020063FF. CMT098 pp.856–857,
878 and 884 describe IPR selection and the independent D and WBUS
loads. The PROM supplies revision 94, the printed patch specifies 98,
and the patch loaded from CON03 supplies 99. HW_REV defaults to FF
as a strap assumption. The synthetic arithmetic test checks unpatched
MFPR SID without cartridge data. This automatic path bypasses the
interactive BOOT58 prompt.
The offsets are expectations for this cartridge only. Neither the disk
contents nor the bootstrap are included in the CI fixture.

VMB then clears its parameter block at address zero. The bench checks
128 consecutive DDR3 longword writes, each byte of the cleared block
and the subsequent saves of R0–R3 at offsets 1C through 2B.

VMB also uses MNEG, ROTL to memory, indexed deferred TSTL/MOVL,
absolute MOVAB and autoincrement CLRB. See INTLOG.MIC pp.210,213
and OSR.MIC pp.1092–1099,1105,1110–1113. The cartridge bench checks
both negative parameter defaults and follows the controller scan through
54A9. It requires 4096 pages of RAM, CSR0 and CSR2 reads and CSR1 bit 28
set by VMB, with no DDR traffic for those registers.

VMB disables cache hits with MTPR CADR and clears MCESR using the
paths in MPRCHM.MIC pp.861,869–871. The cartridge regression checks
each of 507,904 longword clears and subsequent reads from 010000
through 1FFFFF. The next controller probe at F22000 faults and takes
the loaded PCS bus-error path via 2B4B to 2B6D (IANDE.MIC pp.925–929).
The CPU reads the physical vector at 7404, builds the machine-check
frame in external memory and enters VMB at 54C0. The bench checks the
frame length, code, failing address, PC values, MCESR and PSL for each
of 14 absent slots through F3E000, skipping the UI750 at F30000. It requires VMB to restore SP and
clear the error before returning from the scan. Some memory status
fields still read zero. This covers the interrupt-stack path used by
VMB (CMT098 pp.915–917,932–934), not general exception handling.

DC616 replays six register backup entries in insertion order after the
pointer is cleared (EK-KA750-TD-002 §2.6.4.5). Public tests exercise
mixed autoincrement and autodecrement rollback, physical vector reads
with mapping enabled and all byte shift counts for ASHL to a
byte-displacement destination (CMT098 pp.240,1110–1111). DEFIN.MIC inhibits DST.R writes for memory
destinations. The cartridge bench checks that ASHL at 3DCF leaves
R11 pointing at the restart parameter block, that the indexed JSB
reaches 3A01 and that VMB selects slot 8, adapter F30000 and CSR
FFF468 before MTPR IORESET at 481B.

DIV2 and DIV3 (byte, word and longword) use nonrestoring division with two iterations
per DIVFAST loop cycle (EK-KA750-TD-002 pp.272–275, CMT098 pp.231–232,
237–239,250). The tests check signed truncation, overflow, memory
destinations and the branch to IE.INT.DBZ. The three-operand multiply
and divide tests also cover all 36 combinations of integer width,
operation, deferred displacement width and AP or PC base (OS.WRT1
p.1111). They check the result, untouched bytes and pointer, flags,
AP and final PC. EDIV uses OS.QRED and
the shared DIVFAST loop (CMT098 pp.233–239,251). CI covers a register
pair, register-deferred or autoincrement dividend (OS.QRED p.1116), register or register-deferred
quotient and register remainder. Twelve displaced dividend cases cover
byte, word and longword displacements relative to SP or PC. Each checks
a register quotient and a separate run with the quotient at -44(SP).
At OS.RED-READ.EXIT (010E, CMT098 scan 1092), the IRDX dispatch
selects OS.QRED (scans 1116–1118) for the dividend. Twelve tests
use a register-deferred divisor and exercise autodecrement, deferred
autoincrement, absolute, all six deferred displacements, indexed,
immediate and short literal dividends. They check the quotient,
remainder, flags, PC, base register and memory reads. The original
autodecrement case reproduces the same opcode and microaddress as the
UCX PING fault. The hardware snapshot does not include the specifier.

Thirteen additional EDIV cases exercise
a register quotient with a memory remainder through MM.PRB.WRITE.SIZ.00
(p.1001), including indexed, deferred, displacement and stack operands.
Two mapped EDIV tests check the last byte after a translation miss
and a write crossing into a protected page. They check that the quotient
is still untouched during the probe and that a denied write stacks the
faulting address, write code and restart PC. For this path, MA reads
the data address selected from VA while the latch is transparent
(EK-KA750-TD-002 §2.5.2.1 and CMT098 pp.1001–1002, 1005).
The divide-by-zero handler remains open. MOVZBW shares the zero-extension sequence
on pp.210 and 253.

Public CI also exercises
CADR disable and enable, all 1024 invalidations in order and selective
clears of the bus and translation error bits without the cartridge.

MOVQ supports short literals, register pairs, PC-relative and displacement-deferred
sources, register displacement and autoincrement by eight, with PC-relative, register-pair or register-relative destinations (CMT098 pp.211 and 1116–1118). The bench checks the two
longword reads, both halves of the destination and combined NZVC flags.

CMT098 pp.215 and 217 describe ADD3 and SUB3 with a memory destination.
The tests check sized autoincrement, overflow and carry. INSV uses the
rotator sequences on pp.446–449 for nonempty fields. The mapped bench
also checks indexed deferred addressing (p.1109) and updating the hit
group on modified-bit refill (EK-GA750-RM-001 ADK pp.33,36,42).
The tests cover all 32 starting positions, checking adjacent bits, the
number of aligned reads and writes, and preservation of NZVC. Zero-width
inserts evaluate the register or memory base and leave the field and
flags unchanged without a field read or write. Sizes above 32 reach
IE.OPER.FAULT before touching the base. CI checks both paths at all
32 starting positions.

MOVC3 follows CHAR.MIC pp.545–546,555,559–567,570. The test compares
the whole data area after forward and backward copies, including
overlapping ranges, empty inputs, source and destination alignment,
restored PC, R0–R5 and NZVC. Interrupt restart is still untested.

MOVC5 uses the same copy loop with five operands and a fill loop
(CHAR.MIC pp.547–548,554,559,568–570). Tests include shorter and
longer destinations, overlapping copies, all four alignments, nonzero
fill and empty strings. Interrupt restart remains untested.

LOCC and SKPC follow CHAR.MIC pp.552,554,586–587,594–595. CI checks
empty input and each stop position through exhaustion at all four
byte alignments, including NZVC, R0, R1 and preservation of R2. EMUL reuses the
multiply loop with signed high-word correction (INTLOG.MIC pp.225–226).
The regression checks both halves, NZVC, carry and borrow with register
and memory destinations.

ADAWI uses INTLOG.MIC pp.216,245 and the OS.WRT2 address path.
The register form preserves the high word. The memory form checks
VA bit zero before READ.MOD.LOCK and WRITE.UL. Tests cover both
halfword positions, signed overflow, carry, zero and odd-address
reserved-operand entry. The VMS driver adds 00FF to 0001 at 80002D88.
The EXTZV tests include a displacement destination using OS.WRT1
(OSR.MIC p.1110) overlapping the first of two source longwords.

The arithmetic bench covers FFS and FFC (CMT098 pp.438–439 and 442–443)
for register and memory fields through 32 bits, including crossing
fields and searches with no match. FFS, FFC, EXTV and EXTZV tests
also check OS.WRT1 absolute, PC-relative, SP-relative, (SP), -(SP)
and (SP)+ destinations, including SP updates (pp.1110–1111).

The arithmetic bench also exercises signed MULB2, MULW2 and MULL2 with register and memory
operands, including both signs, zero, minimum integers and overflow.
The fast loop performs two add/shift iterations per microcycle, following
EK-KA750-TD-002 pp.267–270 and CMT098 pp.222–223 and 228–230.
Integer overflow traps and three-operand multiplication remain untested.

CMT098 pp.461–465 and 1108–1109 describe register and memory bit branches. Tests
exercise BBS, BBC, BBSS, BBCS, BBSC and BBCC with signed positions and
both outcomes. The aligned physical read and write preserve adjacent bits.
Indexed positions scale in longwords and indexed bases in bytes.
CI checks both for E0–E7, byte increments and decrements, deferred
pointer increments, and indexed byte widths for EA–EF.
BBSSI and BBCCI use the separate CO.BBI-READ path. The microcode
aligns VA and issues BUS 13 followed by BUS 1B. Read Lock checks write
permission and bypasses cache hits. Write Unlock reaches external
memory. The CPU is the only lock requester. Ordinary UBI DMA can
still run (KA750 TD pp.2-134–135). Contention between lock masters
and the 64 microsecond timeout remain unimplemented. CI checks both
outcomes and both bus qualifiers. The disk run covers a mapped BBSSI
at 8000AE01 on bit 16 of 80002BB0.
The OS.BOA-WRT1 and OS.BOA-WRT2 tables (CMT098 pp.1096–1099)
select indexed write bases from the microinstruction's next address.
CI exercises CVTWL and MNEGL with a negative index on -(SP), (SP)+
and @(SP)+. The deferred tests read the pointer before the destination
replaces it. CVTWL clears carry while MNEGL sets it for a nonzero result.

The OS.QRED index path (pp.1100–1101 and 1117) saves the index
before dispatching to OS.BOA-QUAD. MOVQ tests cover indexed source
and destination operands with displacement, register deferred,
autoincrement and autodecrement bases, checking the eight-byte stride.
CLRQ tests also cover indexed absolute and deferred PC-relative bases.

Indexed second operands for BIT and CMP use OS.RED and OS.BOA
(pp.1092, 1094–1095). The tests check byte, word and longword scaling
with register deferred and PC-relative deferred bases.

The CMPC3 bench follows CHAR.MIC pp.545–546, 554–555 and 578–584
with delayed reads. It checks empty strings, all four destination
alignments, matching longwords, bytewise replay after a mismatch,
signed and unsigned byte comparisons, PC restoration and R0–R3.
The CPU saves PCBACK and sets and clears FPD while the instruction
stream buffer fetches the source. Ten cases inject the bus exception
entry before or after the source fetch. They verify the packed R0–R3,
reset the CPU and resume with REI at a relocated PC (pp.609–613).
The control-store index on p.1406 places the byte compare at B2B
(line 23768) and the unpack step at B28 (line 25071). Interrupt
restart is still untested.

The arithmetic tests cover BITB/W/L (CMT098 p.208), register ASHL for every signed byte count
(CMT098 pp.223, 240–241), memory EXTZV across one or two physical longwords
(pp.440–443), register and memory AOBLSS and AOBLEQ (pp.470–471), JMP (p.460) and the common PUSHAB/W/L stack write (p.212).
CMPZV and EXTZV share the zero-extension path on pp.440–445.
CMPV uses the signed extraction path before the common comparison
(pp.441,445). Tests compare nine-bit fields in registers and memory,
including fields crossing into the next register or longword. Tests also
cover CMPV and CMPZV with byte, word and longword displacements in both
PC-relative and register-relative deferred modes. OS.VADD entries 139
and 13A use 4D6 to read the pointer before fetching the field (p.1109).
FFS, FFC, CMPV, CMPZV, EXTV and EXTZV also use the same OS.VADD
modes as bit branches. Tests check absolute bases, one-byte updates
for direct bases and the four-byte advance for a deferred pointer.
OS.MOD entries 119 and 11A likewise use 4CA to read a longword
pointer before the sized modify cycle (p.1103). Byte, word and
longword INC/DEC tests include the @4(AP) mode used by BACKUP.
CASEB/W/L tests cover register and literal limits, table lookup, default dispatch and
condition codes (pp.474–475).

EK-GA750-RM-001 scan p.261 specifies that both IRD1 decode operations
clear all six status flags. PUSHR and CALLG share the register scan and
use FLAG3 to choose their exit (CMT098 pp.488–497 and 509–511).
The CALLG and RET test uses an aligned stack and a zero procedure
mask (RET on pp.498–503). CALLS tests check aligned entry with a
short literal argument count, PC-relative destination, all four IV/DV
combinations and R2–R11 saved
(CMT098 pp.488–497). RET restores the register mask, AP, FP and PC,
then discards the count and three arguments (pp.498–503). POPR follows pp.512–514. A separate test covers
sparse masks, bit 15, explicit SP restoration and preserved NZVC.
SOBGEQ and SOBGTR support register, register-deferred, long PC-relative
and indexed memory counters (pp.472–473). The indexed tests use OS.MOD pp.1102–1103
and shared base address calculation on pp.1094–1095. INCW and DECW
also test a deferred base and preservation of the adjoining halfword.
The packet routines also use TST and narrow clears (pp.208, 214).

CMT098 scan pp.208, 210, 212, 466 and 1105–1106 cover CMP, MOVA,
PUSHL, BLBS/BLBC and address calculation. Tests exercise signed and
unsigned comparisons at all three widths, both low-bit branch outcomes
and MOVA with register deferred, displacement and PC-relative sources.
Indexed OS.ADD uses the same base computation as indexed OS.RED
(CMT098 pp.1094–1095 and 1106). The bench checks PUSHAB with distinct
base and index registers. The BBS test uses a displacement-deferred
pointer on the stack (p.1109).

CVTBL, CVTBW and CVTWL use sign extension before OS.WRT1
(CMT098 p.209). Tests verify both signs, zero, preservation of the
upper half of the CVTBW destination and clearing V and C
(EK-KA750-TD-002 p.318).

CMT098 pp.210, 214, 248, 253 and 1110–1111 describe MOVZBL, MOVZWL,
CLRL and OS.WRT1. Zero-extension sources currently cover registers,
short literals, immediates and memory via OS.RED. The physical destination path supports
registers and selected aligned longword modes. MTPR uses the processor
register selection and output paths on pp.855–856, 858–861,
867–869, 871 and 873. CI uses a shorter synthetic dispatch. Kernel writes
to TXDB (data and ID 0F functions 0 through 4), CSTS, CSTD,
IPL, PCBB, SIRR, SISR and SCBB are enabled. SCBB writes
clear the low nine bits (pp.860, 864). RXCS and TXCS
sample bit 6 for interrupt enable. The diagnostic supervisor writes
00010000 hex to TXCS, leaving interrupts disabled (MPRCHM.MIC line 35445). MFPR reads
back the enable and ready bits. Other IPR writes, console
functions and privilege faults stop as unsupported pending trap handling.

BIS2/3 and BIC2/3 (CMT098 pp.220–221 and 247) have register and memory tests
for byte, word and longword data. BIS3 preserves the result in TEMP1
across OS.WRT1 while computing the destination address.

The DD polling routines use MFPR (CMT098 scan pp.875–877, 879, 882,
884), register-base bit branches (pp.464–465), RSB (p.479) and ROTL
(p.213). A separate bench holds CSTS busy across two polls, then checks
one transmit write and the return through the stack.

PUSHR uses the physical write probe in CMT098 scan pp.510–511.
The scan on p.79 specifies BUT/UVCTR as 1E, matching the word at 0CA8.
The register scan and descending stores are on pp.490–495 and 497.
The delayed-memory regression checks short literal, immediate and register
masks, including the empty mask, bit 15, the original SP, and unchanged
NZVC. CI uses a synthetic loop that rescans after each write. The local DEC
listing also exercises the consecutive-register path. For the fallback on
pp.510–511 and 515, the bench injects a denied initial 60-byte probe.
With mask 0106 it checks a second write probe at SP minus 12, followed
by the three stores in descending register order. This isolates the
retry logic. Full mapped fault handling and word-sized memory sources
for PUSHR still need coverage.

### EVKAA register field faults

On tape 7 (BE-S200I-DE), EVKAA V7.2 exercises INSV R3,R4,R5,R6 at
5BD0. A position above 31 with a nonzero size must leave R6 intact.
CMT098 VFIELD.MIC pp.446–449 rotates R6 right at 0285 and reverses
that rotation via RL.RR.P at 0268 or 0269 before IE.OPER.FAULT. Include
both entries when preparing a board image. On p.437 check 026C and 026D
against the symbolic PL and SL sources (ROT 2C and 2E). Reading B as 8
in those rows preserves parity but selects different rotate operations.
The regression checks the register pair and flags at fault entry.
