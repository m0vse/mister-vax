# Native integer instruction recovery

The native IRDX recovery now covers all **145 opcode rows / 1,160 PROM addresses**
in CMT098's `INTLOG.MIC` tables, printed pp.245–257, `MPRCHM.MIC` p.884 (MTPR/MFPR and CHMx), `CONTRL.MIC` pp.478–483 (control instructions), and `PCALL.MIC` p.502 (procedure calls). The previous recovery covered
six opcodes / 48 addresses. Both counter values, register/memory inputs and FPA
states are represented, including the different FPA multiply/EMUL targets.
The other **111 opcode groups / 888 addresses remain upstream and unverified**.
This is not recovery of the entire native decoder or verification of the full ISA.

[firmware/native-irdx-intlog.json](../firmware/native-irdx-intlog.json) records
mnemonics, exact table pages, targets, OSR load controls and signatures of the
corresponding words in the pinned physical ROM. Signatures identify the installed
ROM revision; they are **not independent transcriptions of its microinstructions**.
The generator preserves all other PROM entries and emits its catalog hash and
original/prepared PROM hashes in `rom/native-irdx-recovery.json`.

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
branches and an aligned decrement loop. A recovered entry alone does not count
as an executed instruction: multiply, divide, most addressing modes, exceptions
and FPA operation remain unverified.

`python3 scripts/run_decode_regression.py` checks all 1,160 IRDX entries through
actual PROM models and includes CCC flags/branch truth tables, E13 overlap,
ALP extension polarity and DSIZE updates. Each component check rejects an
isolated removal of its correction. These scripts run in investigation CI;
the existing sampled MiSTer console regression and Quartus workflow remain
separate validation of the FPGA configuration.

## Open integration failures

These stricter probes remain available and **currently fail**:

```
python3 scripts/run_console_program.py --program integer-memory
python3 scripts/run_console_program.py --program unaligned-backward-branch
```

The first loses the following operand specifier after memory-destination
MOVL/ADDL2 (the observed XB stream contains released ones). The second can fetch
an incorrect operand after a backward branch whose target straddles an XBUF word
boundary. The intended result is a HALT with R6=0; the observed run stalls with
unknown downstream state. The passing default suite does not establish these
paths. No request-spacing workaround has been added for them. Their relationship
to the existing experimental MIC completion serialization remains unresolved.

The terminal should eventually resemble a real LA34, as requested. That visual
follow-up is separate from the current CPU work.
