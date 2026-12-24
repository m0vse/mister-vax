# Original hardware source index

The [local KA750 reference library](ka750-reference-library.md) records the
archived copies and their verified checksums.

Source: [Peter Bosch’s VAX-11/750 resources](https://pbx.sh/v750resources/), inspected 2026-12-21. These links have been indexed; the linked scans have not yet been reviewed in full.

- [CMT098.MCX - Microcode revision 098 listing (microfiche scan)](https://pbx.sh/files/comet/0187_CMT098_MCX.pdf)
- [EK-D5283-SG-002 - VAX 11/750 Magic book (overview of hardware for field service technicians)](https://pbx.sh/files/comet/EK-D5283-SG-002_VAX_750_Magic_Book_Jan83.pdf)
- [EK-KA750-TD-002 - VAX 11/750 CPU Technical Description](https://pbx.sh/files/comet/EK-KA750-TD-002_VAX_750_CPU_Technical_Description_Mar81.pdf)
- [Introduction to the COMET Microarchitecture](https://pbx.sh/files/comet/Introduction_to_the_COMET_Microarchitecture_198003.pdf)
- [VAX 11/750 Level II support course Student Workbook](https://pbx.sh/files/comet/VAX-11_750_Level_II_Student_Workbook_1980.pdf)
- [EK-GA750-RM-001 - COMET Gate Array Reference manual, split per chip](https://pbx.sh/files/comet/EK-GA750-RM-001/)
- [AA-H531A-TE - MICRO2 Users Guide (Microassembler documentation)](https://pbx.sh/files/comet/AA-H531A-TE_MICRO2_UsersGuide_Jun79.pdf)
- [MP01024 KA750 Field Maintenance Print Set (August 1983)](https://pbx.sh/files/comet/MP01024_KA750_Field_Maintenance_Print_Set_Aug83a.pdf)
- [MP01024 KA750 Field Maintenance Print Set (April 1985)](https://pbx.sh/files/comet/MP01024_KA750_Field_Maintenance_Print_Set_Apr85a.pdf)
- [MP01024 KA750 Field Maintenance Print Set (September 1980)](https://pbx.sh/files/comet/MP01024_KA750_Sep80_Schematics.pdf)
- [MP01390 750PCS Field Maintenance Print Set (patchable microcode store)](https://pbx.sh/files/comet/MP01390_750_PCS_May83_Schematics.pdf)
- [K-RM-1175X Rev A, VAX 11/750 & 11/751 Revision Control Document, Nov 1990](https://pbx.sh/files/comet/1175xrva.txt)
- [MICRO2 and associated tools (on Bob Supnik’s website)](https://simh.trailing-edge.com/semi/ucode_tools.html)

## How these affect the investigation

The 1980, 1983 and 1985 field-maintenance prints provide board-level references for DPM/MIC/CCS/UBI reconstruction. Select a matching hardware/microcode revision before resolving discrepancies. The 750PCS prints describe patchable control-store hardware; do not assume they match the base PROM store. The 1990 revision document may identify later ECO requirements. The student workbook may help reconstruct commissioning and diagnostic procedures.

This index does not supply a verified microcode binary or the author’s system testbench. Those gaps remain open.

## Firmware and diagnostic media

- [Original 11/750 TU58 images](https://iamvirtual.ca/VAX11/VAX-11-software.html): includes Micro DPM, Micro MIC and Micro Patch tapes. See [recovery findings](firmware-recovery.md).
- [Bitsavers binary-media mirror](https://bitsavers.trailing-edge.com/bits/DEC/vax/): targeted ROM/media checks recorded in the recovery findings.
- [KDB50 microcode listing](https://archive.org/details/bitsavers_decvaxbiKDSep88_60898789): user-supplied VAXBI storage-controller reference for a future machine; not KA750 CPU microcode.
