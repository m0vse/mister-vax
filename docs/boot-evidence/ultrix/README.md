# ULTRIX 4.5 VAX CD on the KA750

The [MiSTer serial log](CON03-DUA1.txt) records a successful secondary
bootstrap followed by a kernel panic. Leave the blank RD54 on DUA0.
This test uses CON03 on DDA0 and the VAX CD on DUA1 (174256128 bytes,
SHA256 bcd79ee82c8bb0c923280150aff8e45725b1163d80d3c516efa957258f036a70).

Direct `B DUA1` enters the disk bootstrap at offset C. That path tries to
open vmb.exe, absent from the CD root. The call returns -1 and a HALT at
0028036F leaves PC 00280370 with reason 06. Reproduced in RTL and on MiSTer.

For the alternate path enter the commands in the log at their respective
prompts. The register values follow CON03 DUABOO.CMD with unit 1 and
R5 bit 3 for block boot. The private board simulation takes
`+dd +large +flags +ultrix +iso +disk=<CD> +tape=<CON03>`.
It checks the cassette reads and stops at Ultrixboot. Public CI checks
the DUA1 ROM handoff using synthetic media, without DEC binaries.

The CD's standalone vmunix panics after entry at 5219 on both MiSTer and
SIMH VAX-11/750. Its symbols lack the ka750 routines found in the ROOT
dump's generic vmunix. The two kernels serve different purposes.

DEC's [Guide to Installing ULTRIX and UWS 4.3A, section 3.12](https://vtda.org/docs/computing/DEC/Ultrix/AA-PBLOF-TE_Installing_ULTRIX_UWS_4.3A_Jul93.pdf#page=61)
describes standalone TU58 media for the 11/750. This earlier guide
does not establish which 4.5 kits include them.
