# Native integer instruction recovery

The complete native IRD1 (1,024 addresses) and IRDX (2,048 addresses)
PROM contents are recovered from the original ECKAB V09.01 tape's C2–CD
comparison tables. Tests C2/C3 and C4/C5 provide IRD1 address and ROM OS INH
for both FPA and FPD states. C6/C7, C8/C9, CA/CB and CC/CD provide IRDX for
each counter, register/memory and FPA state. The indexed table references
are verified in the original overlay instructions, and each table is hashed.
C6's deferred operand mode contributes CS address bit 3 for the OSR.MIC
operand routines. The generator removes that contribution only for those
six operand-handler entry blocks.

The generated [native-ird-diagnostics.json](../firmware/native-ird-diagnostics.json)
contains all 3,072 logical address and inhibit values. The independent
CMT098 `INTLOG.MIC`, `MPRCHM.MIC`, `CONTRL.MIC` and `PCALL.MIC` transcription
in [native-irdx-intlog.json](../firmware/native-irdx-intlog.json) agrees with
all 1,160 entries it covers. The installation packs E20/E21, E27/E10/E11
per DPM18 and records original/prepared PROM hashes. The gate-level test
checks every recovered entry through the actual PROM models. Compatibility
mode and DSIZE are separate, and dispatch verification does not establish
complete VAX instruction execution.

The 6,144-word control-store image remains unchanged. DPM18 E27/E10/E11 specifies
PROM address and data-pin packing. CMT098 pp.208–244 supplies the integer routine
labels; `OSR.MIC` supplies operand handlers. The default `IE.BAD.IRD` target is
03F8 (printed p.918, PDF page923). Page numbering diverges later in the PDF, so
use printed headings when locating references. A damaged DIV2 address in p.232's
scan is resolved as 0309 by matching its complete microinstruction to the dump,
not by accepting the OCR's apparent 0307 (which contains a different operation).

## Circuit corrections

- **DPM10 E13, 74LS374:** register the DPM18 IR bus on BUF M CLK L before CCC.
  The previous direct connection exposed the next opcode while the old
  instruction finished its flags. The CCC register clock edge remains unchanged.
- **DC610 pp.93–98:** CTRL1 tests stored NZVC against the branch opcode. It is
  not an ALU STATE read. Implement integer operation flags, including INC carry,
  DEC borrow, CMP's normalized N, subtraction borrow and logical carry retention.
  Unsupported instruction-specific operations still produce unknown values.
- **DPM20 E13 decode PROM / CMT098 DEFIN.MIC:** WCTRL2F selects BRATST. General
  CC fields also apply to WCTRL actions such as WDR<-WB (2E); the upstream
  `zzz01z` pattern excluded them. Literal cycles retain their separate decoding.
- **DC608 p.64 and DPM01–08:** MB EXTEND EN L is active low. Invert it at the
  ALP's internal positive-polarity mux interface. The former connection extended
  the low byte and bypassed extension where it was needed.
- **DPM19 data-size mux:** include the DSIZE latch in combinational evaluation.
  Otherwise byte-to-long conversions could retain the preceding word size.

Primary references: [CMT098 listing](https://pbx.sh/files/comet/0187_CMT098_MCX.pdf),
[MP01024 schematics](https://pbx.sh/files/comet/MP01024_KA750_Field_Maintenance_Print_Set_Apr85a.pdf),
[gate-array reference manual](https://pbx.sh/files/comet/EK-GA750-RM-001/).
The VAX register byte/word rules preserve untouched upper bytes; explicit CVT
instructions sign-extend. This differs from PDP-11 MOVB.

## Execution and CI

`python3 scripts/run_console_program.py` retains the original MOVL/INCL/HALT
START/CONTINUE test and adds hand-encoded programs deposited through the real
console. No host instruction interpreter, register injection or replacement
microcode performs execution. Checks compare returned register values and HALT
resume PCs and verify every traced ROM word against the physical dump.

The additional programs cover integer register arithmetic/logical operations,
byte/word register preservation, MOVZ/CVT extension, carry/overflow/signed-compare
branches, an aligned decrement loop and byte stores with autoincrement. They also
exercise memory-destination ADDL2 and BISL3, then run register-destination BICL3
with the same memory operand. The original console must see the BICL3 result
of 18 in R9 and the preceding BISL3 result of 1A at physical address 2000.
A recovered entry alone does not count
as an executed instruction: multiply, divide, most addressing modes, exceptions
and FPA operation remain unverified.

`python3 scripts/run_decode_regression.py` checks all 3,072 native IRD1/IRDX entries through
actual PROM models and includes CCC flags/branch truth tables, E13 overlap,
ALP extension polarity and DSIZE updates. Each component check rejects an
isolated removal of its correction. These scripts run in investigation CI;
the existing sampled MiSTer console regression and Quartus workflow remain
separate validation of the FPGA configuration.

## Open integration failures

The unaligned backward-branch probe remains available:

```
python3 scripts/run_console_program.py --program unaligned-backward-branch
```

The probe can fetch an incorrect operand after a backward branch whose target
straddles an XBUF word boundary. The intended result is a HALT with R6=0.

DC624, DC627 and DC623 qualify WRITE IF NOT RMODE with DST RMODE. The Verilog
implementations of these BUS CYC DEC outputs previously recomputed only when
the latched BUS field changed. CAK could then continue allocating a cache write
when the destination changed to a register. The integer-memory regression
detected this as cached 18 at address 2000 even though CMI had written 1A.

The terminal should eventually resemble a real LA34, as requested. That visual
follow-up is separate from the current CPU work.
