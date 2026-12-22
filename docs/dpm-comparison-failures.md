# Seven comparison failures: repairs and remaining system dependencies

Five complete original diagnostics now pass on `ka750_dpm`, with all original
comparisons retained and an injected WBUS fault detected by each test:

| Test | Description | Instructions | Comparisons | Executed microinstructions |
| --- | --- | ---: | ---: | ---: |
| 01D | ALU Functions | 892 | 88 | 880 |
| 030 | ALK Gate Array #5 | 51 | 4 | 26 |
| 063 | BCD to Numeric | 63 | 7 | 36 |
| 0B7 | Status flags using WCTRL | 34 | 4 | 20 |
| 0B8 | Step counter using WCTRL | 34 | 4 | 20 |

**06B and 0DC still fail in the standalone DPM fixture.** Their initial
comparison failures do not establish isolated DPM defects: both require
hardware outside that fixture. Independently verified ADD and CCS corrections
and regressions are included, but do not count as complete passes for those
two tape diagnostics. Required original-diagnostic coverage is now 41/232.

## ALP/CLA arithmetic and shifting: 01D

The [DC608 ALP reference](https://pbx.sh/files/comet/EK-GA750-RM-001/EK-GA750-RM-001-ALP-DC608.pdf),
printed pp.62–69, specifies binary arithmetic, BCD adjustment, separate shift
input pins, and carry propagate/generate outputs. The original ALP model had
incorrect generate equations, inverted internal carry qualification, and a
BCD-add qualification that selected subtraction. The repair preserves the
raw ALU network and derives its carry flags from that network. Quasi-BCD add
flags use the complete published Tables 3/4, including non-decimal inputs;
these cannot be replaced with a generic decimal `A+B>9` rule.

The high serial input was also incorrectly connected to the low serial input.
DC608 pp.63/67–68 distinguish ALU SHF DATA0 L and DATA3 L. The
[DPM print set](https://pbx.sh/files/comet/MP01024_KA750_Field_Maintenance_Print_Set_Apr85a.pdf#page=19),
DPM01–08, connects these serial pins between ALP slices and to the ALK.
The existing misleading WMUX case labels are left alone: their combined
select/data mapping already implements the intended direction.

The [DC612 CLA reference](https://pbx.sh/files/comet/EK-GA750-RM-001/EK-GA750-RM-001-CLA-DC612.pdf),
printed pp.110–114, Table 2, defines binary slice order 0,1,2,3,4,5,6,7 and
BCD order 6,7,4,5,2,3,0,1 from least to most significant. The original model
implemented only binary carries, had an incorrect propagate index in one
term, and tied the BCD carry output inactive. Both carry chains and their
mode-qualified outputs are now implemented. The optional FPA sign/overflow
logic remains outside this repair.

Regression: 32,768 ALP arithmetic/serial-input cases, valid-digit BCD arithmetic,
all 256 input pairs from each published quasi-BCD carry table, and 262,144 CLA
carry cases. Tests also require the unrepaired upstream models to fail.

## ALK word size and fast clocks: 030

The [DC615 ALK reference](https://pbx.sh/files/comet/EK-GA750-RM-001/EK-GA750-RM-001-ALK-DC615.pdf),
printed p.47, selects the bit-15 boundary for word DSIZE=01; the original
routing selected 10. Printed pp.42/49 define MULFAST/DIVFAST and assert DOUBLE
ENABLE only in their loop cycles, with LLIT inactive. The original decode
used the wrong opcode bits and never enabled the fast clocks exercised by
030. The repair decodes the documented fast opcodes and explicitly gates
with the LLIT and LOOP conditions. The actual SAC generates the extra QD
clock; the interpreter does not add one.

Regression: all 1,024 ALPCTL values in both LLIT/LOOP states, plus byte, word
and longword Q-pin routing. The original four comparisons, including the
fast multiply result, now pass.

## SRM conversion pin map: 063

[DC613 Table 3](https://pbx.sh/files/comet/EK-GA750-RM-001/EK-GA750-RM-001-SRM-DC613.pdf#page=10),
printed p.337, lists **R00** at CVTPN's SB04 output. The earlier repair
misread this as R08, and its unit test repeated that transcription. A larger
render of the original scan resolves it. Both the model and reference vector
are corrected; all seven original comparisons now pass. DPM09 supplies the
bit-striped SRM wiring used to translate those pin names into local slices.

## PHB WCTRL operations: 0B7/0B8

The [DC629 PHB reference](https://pbx.sh/files/comet/EK-GA750-RM-001/EK-GA750-RM-001-PHB-DC629.pdf),
printed pp.257–261, specifies GS=5 for status-flag writes, GS=6 for the step
counter, GS=7 for PSL high flags, and GS=4 for PSW. The status write decode
incorrectly used GS=6, and the PSL/PSW meanings were reversed. The output
readback sensitivity list also omitted the stored flags and counter. Those
are corrected. DPM17 connects the PHB, and DPM20 E51 supplies its Good
Samaritan ROM decode. The ROM outputs themselves were already correct.

Regression: all 64 flag values, independent counter writes, PSL/PSW high-flag
preservation, and live readback while the read select stays asserted.

## Prefetch incrementer: verified ADD fixes, complete 06B still failing

The original [ECKAB listing](https://bitsavers.trailing-edge.com/pdf/dec/vax/microfiche/750/ECKAB-9.2__11-750_DPM___MICRO_DIAG__EP-ECKAB-DL-9.2__JUN_1987_bw.pdf#page=522),
PDF p.522, explicitly explains that PC+4 cannot be read directly onto MBUS.
06B therefore tests it through instruction prefetch. Its algorithm clears
cache/TB, disables CMI, enables memory management/TB/cache, writes address-tagged
data into cache, then checks XB0/XB1. It requires a working MIC and the
original CPU initialization sequence.

A full-MIC integration probe reproduced the failed first cache/XB comparison
and exposed initialization/trap/stall dependencies. Simply connecting MIC
outputs does not implement those prerequisites. That probe is not installed
as a passing baseline, and no host writes populate cache, TB or XB arrays.

The [DC609 ADD reference](https://pbx.sh/files/comet/EK-GA750-RM-001/EK-GA750-RM-001-ADD-DC609.pdf),
printed pp.19–21, did establish separate real defects: the low byte adds four
independently of incrementer carry-in; higher bytes add the incoming carry;
incrementer carry outputs are active low; adder carry-generate is calculated
from A+B independently of carry-in. The generated model now follows those
rules. The actual `memaddr` four-chip chain, including its 74S182, is tested
across byte wraps and inter-byte arithmetic carries. Another regression
extracts all 31 PC addresses from the hash-verified original 06B tape and
checks their PC+4 results through the actual ADD/MEMADDR RTL. MIC03
([print-set PDF p.65](https://pbx.sh/files/comet/MP01024_KA750_Field_Maintenance_Print_Set_Apr85a.pdf#page=65))
confirms ADDs E142/E109/E156/E163, their ICI/ICO cascade and the E164 74S182
connections used by that test. These 451 module
cases pass, and the upstream ADD model fails the regression.

These module results do **not** replace 06B's original cache/XB comparisons.
Full 06B remains a system-integration task requiring monitor cache/TB
initialization and coherent MIC prefetch/trap/stall operation. The original
[ECKAA INIT_THE_WORLD listing](https://bitsavers.trailing-edge.com/pdf/dec/vax/microfiche/750/ECKAA-8.7__VAX_11-750__UDIAG_MONITOR__EP-ECKAA-DL-8.7__JUL_1986_bw.pdf#page=161),
PDF p.161, calls CPU_INIT, DISABLE_CMI and FETCH_0. FETCH_0 (PDF p.113)
fetches the real base control-store word at address zero; the standalone
clock-reset adapter does not implement that original initialization sequence.

## CCS: verified bank-selection fix, complete 0DC needs the base ROM

The [CPU Technical Description](https://pbx.sh/files/comet/EK-KA750-TD-002_VAX_750_CPU_Technical_Description_Mar81.pdf#page=112),
Figure 2-27, printed p.2-51 (PDF p.112), shows six 1K ROM banks selected by
CS ADDR<12:10>, with CS ADDR13 inhibiting the decoder. No base ROM bank may
drive the DCS/WCS region at 1800–1FFF or addresses with bit13 set. The model
previously read its unpopulated 8K array in the DCS/WCS region, and its
bit13-disabled value supplied only forty ones in an eighty-bit word. It
now releases all eighty outputs outside 0000–17FF.

Regression: all output fields from the twelve previously scan-verified ROM
words, unknown data for a selected missing word, and all-ones release in the
DCS, WCS and disabled address regions. The temporary ROM contains only those
twelve words. Unrecovered locations remain X; the test does not fabricate a
complete ROM. The upstream CCS model fails this regression.

The original [0DC description](https://bitsavers.trailing-edge.com/pdf/dec/vax/microfiche/750/ECKAB-9.2__11-750_DPM___MICRO_DIAG__EP-ECKAB-DL-9.2__JUN_1987_bw.pdf#page=1296),
PDF pp.1296–1297, scans **all CPU microcode** using the RDM address counter
and parity-check clock mode. It expects a deliberate parity error at 17FD
to stop the scan at 17FF; an error elsewhere stops two addresses after the
bad word. Neither a complete verified base ROM nor that RDM scan mode exists
in the current fixture. A good-parity substitute ROM, zero filling, or a
hard-coded 17FF response would invalidate the test. Full 0DC remains failing.

## CI enforcement

The five new full passes are added to `firmware/dpm-suite.json` with exact
instruction/comparison/hardware-trace counts. Each must detect a real WBUS
capture fault through an original tape comparison. The unit regressions above
run in the existing required diagnostic job; the catalog sweep retains the
unresolved complete 06B/0DC failures in its artifact. Upstream submodule
revisions are unchanged: all chip repairs apply to the generated build copy.
