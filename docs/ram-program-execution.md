# Programs from RAM through the original console

The MOV/INC-only recovery described below is the original milestone. See
[native integer instruction recovery](native-integer-instructions.md) for the
expanded 97-opcode table, circuit corrections, current CI scope and open probes.

The original ROM's `S` (START) and `C` (CONTINUE) commands execute a small native
VAX program deposited into CMI RAM. The test uses the actual DPM/MIC/CCS RTL;
there is no host VAX instruction interpreter or substitute console parser.

Set the front panel to **Local**, power-on action **Halt**, and select
**Start VAX ROM console**. On a build containing this change, type:

```
D/P/L 1000 56788FD0
D/P/L 1004 00501234
D/P/L 1008 000050D6
D/G 0 0
S 1000
E/G 0
C
E/G 0
```

The deposited bytes represent `MOVL #12345678,R0; HALT; INCL R0; HALT`.
START returns `00001008  06` and R0 examines as `12345678`. CONTINUE resumes at
1008, returns `0000100B  06`, and R0 examines as `12345679`. The printed PCs
are the saved resume positions after each HALT. Use the original console's
single-letter commands; typing the full words is not supported by this parser.

## Recovered hardware and firmware

- [DC622 manual](https://pbx.sh/files/comet/EK-GA750-RM-001/), pp.164–171:
  IR latch, OSR register, native addressing-mode branches, RNUM, displacement
  sizes and IR/OSR readback. The upstream DC622 was a constant-output stub.
  The new module also transcribes the compatibility-mode tables; executing
  compatibility-mode programs has not been verified.
- DC629 pp.260,265: first-IRDX state, IRD address control and RNUM load truth
  tables. The address-control outputs were undriven upstream.
- [MP01024 schematics](https://pbx.sh/files/comet/MP01024_KA750_Field_Maintenance_Print_Set_Apr85a.pdf),
  DPM10/DPM18: connect the actual IR bus to CCC and include CCC's WBUS
  contribution in the DPM wired-AND resolver. Release CCC's unused WBUS4 pin.
  DC610 pp.94–96 and CMT098 Table2 specify retained ALUS state, signed/unsigned
  state and MOV/INC condition codes. The expanded integer flag implementation and remaining unknown operations
  are described in the follow-up linked above.
- UBI15 E98 and DC630 pp.150–151: functional INT register subset for PSL
  IS/current mode/previous mode/IPL, ASTLVL and highest software priority.
  START writes these fields and HALT reads them to check privilege. Interrupt
  arbitration, interrupt granting and REI vectors are not implemented here.
- DC607 p.221: the upper instruction byte drives XB except during unrotated
  XB-to-DBUS readback. The upstream enable ternary selected the reverse cases.
- D-CS-5413795-0-1 and CMT098 DEFIN notes10/11: front-panel Halt is encoded
  `11`. The native console fixture previously supplied `00` (Restart/Boot),
  which restarted after HALT instead of leaving the console prompt.

### Instruction-decode PROM reconstruction

The 6,144-word physical control-store ROM remains byte-for-byte unchanged:
SHA-256 `c725edee1b332afb0e14b071c1316c23f1fd7df0ba88dd4c4a95c4ba6b6380f1`.

The separate upstream native IRDX PROM tables do not dispatch these instructions
to the routines in that image. For example, their MOVL register slot decodes to
03F5, while [CMT098](https://pbx.sh/files/comet/0187_CMT098_MCX.pdf) p.210 identifies
`IL.MOV.B.W.L.REG` at 00F1. The physical dump's complete word at 00F1 agrees with
the listing. This is a table-content discrepancy; its upstream cause is unknown.
Trial polarity changes do not resolve it and are not part of this implementation.

`scripts/ird_proms.py` reconstructs exactly 48 entries: MOVB/W/L and INCB/W/L,
both FPA states, both register-mode inputs and both IRDX counter states.
It follows DPM18's E27/E10/E11 pin packing and CMT098 pp.210,216,251,253,1105:

| Instruction | IRDX count0 | IRDX count1 | OSR control |
|---|---|---|---|
| MOVB/W/L, register | 00F1 | 00EE | Load at count0 |
| MOVB/W/L, memory | 0150 (`OS.WRT2`) | 00EE | Load at count0 |
| INCB/W/L | 0243 | 03F8 (`IE.BAD.IRD`) | Inhibit |

Installation checks the complete control-store words at the four executable
targets, rejecting a different ROM revision. The generator preserves every other
upstream IRDX nibble and records original/prepared hashes and all changed entries
in `rom/native-irdx-recovery.json`. MiSTer provenance includes this report and
hashes every auxiliary PROM image. The PROM models return stored pin values when
enabled and release when disabled, following the Signetics device behavior.

This is a verified instruction subset, not a complete VAX ISA implementation.
The remaining auxiliary decode entries have not been independently verified.
Byte/word instruction execution and memory-destination MOV need further system
tests despite their recovered table entries. Full cold boot, virtual memory,
interrupts, devices and OS boot remain further work.

## Regressions

`scripts/run_decode_regression.py` tests all 256 native specifiers, exhaustive
PHB control rows, all 48 recovered PROM entries, DSIZE, HALT decode, MDR XB
drive/release, ALUS retention and INT registers. Each bench also rejects an
isolated removal of its correction.

`scripts/run_console_program.py` deposits the program through the real console,
checks both R0 results and both HALT resume PCs, and verifies every executed
ROM word against the pinned dump. It drains its observational trace
through RDM while the console is idle; it does not change architectural state.

The MiSTer integration bench repeats the commands through keyboard events,
the terminal, sampled FPGA state and the DDRAM model without those RDM trace
checkpoints. CI runs both paths alongside the existing memory, original TU58
diagnostics and Quartus fitting checks. This does not establish timing or
behavior on a physical MiSTer until the resulting RBF is tested there.
