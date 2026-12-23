# Local Bitsavers VAX-11/750 references

The user supplied these PDFs from `bitsavers.informatik.uni-stuttgart.de` into
`downloads/bitsavers/750/`. They remain local reference assets, not committed
PDF copies. Page references below use the PDF page number, starting at one.

## RDM findings relevant to the MiSTer image

`VAX-11_750_Level_II_Student_Workbook_1980.pdf`, PDF pp.214–224, contains the
Remote Diagnostics student guide (printed chapter 6). Page 221, Figure 6-2,
shows separate CPU, TU58, local-terminal and remote-modem UARTs, the 8085,
diagnostic store and WBUS registers. This supports the implemented subsystem
architecture; it does not supply the missing L0006 UART interrupt wiring.

Pages 219 and 224 describe the REMOTE, TEST, CARRIER and FAULT indicators.
The original software controls them, and FAULT should extinguish after its
startup checks. Complete RDM indicator and modem behavior remains further work;
the current image's scope is the original Local RDM/ECKAA monitor path.

### Revision differences to retain

The early workbook is not a substitute for later circuit sheets or the actual
firmware image. Page 222 labels 6 KiB of PROM and 13 KiB of microdiagnostic-monitor storage.
Monitor storage is not necessarily total board RAM: the actual ECKAA load base
8400 leaves 1 KiB of RDM workspace within the modeled 14 KiB RAM. The preserved
later V26 ROM has complete 8 KiB coverage. Keep the verified ROM image and its
RAM self-test range rather than deriving new address limits from the simplified
training illustration.

Page 223, Figure 6-4, labels F820 bit 4 `CON HALT H`; the later ECKAA definitions
use the software name `CPU_RUN`. CPU-channel console forwarding is not yet
implemented: the present Local RDM session supplies this input low while the
VAX console path is deselected. Full CPU-channel state routing needs separate
verification before that feature is enabled.

The same figure lists Remote/Remote-Secure encodings differently from the
later front-panel circuit drawing already used by the project. Local=10 and
Secure=11 agree. The Local path used for the test image is unaffected; Remote
operation is not claimed verified. Preserve this discrepancy for the eventual
L0006 and panel-revision comparison rather than silently choosing a textbook
value over the circuit drawing.

The downloaded engineering sets contain CPU/system/PCS/interface drawings and
RDM-facing connector signals, but no identified L0006 RDM circuit-sheet set.
Search hits for `8251` in CCS PROM sheets include OCR of `82S137`, so those are
not evidence of recovered UART schematics.

## MP01024 / MP01377 sheet-index check

Following the user's suggestion, both supplied print sets were checked beyond
keyword hits, using their contents pages and drawing title blocks:

- **MP01024, September 1980 scan, 153 PDF pages:** contents on pp.1–2 enumerate
  L0002 DPM, L0003 MIC, L0004 UBI, L0005 CCS, M9313 UET and the control panel.
  The panel circuit is `D-CS-5413795-0-1` on p.150. No L0006 section is listed.
- **MP01377, December 1982 scan, 64 PDF pages:** contents on pp.2–3 and the
  drawing directory on pp.8–13 cover the base system, cabinets, harnesses,
  backplane and serial TU58 electronics. The schematics on pp.48–49 are
  `D-CS-5413489-0-1`, titled TU58 Electronics / Serial. That controller has
  its own 8085 and 6402 UART; it is distinct from the four-UART L0006 RDM.
- The previously used **April 1985 MP01024 scan, 282 PDF pages**, also has a
  contents page covering DPM/MIC/UBI/PCS/UET/panel; no L0006 entry was found
  there. This does not rule out an RDM supplement or another edition.

The Stuttgart FTP directory contains the same sixteen files indexed below.
Its microfiche/750 directory includes an ECKAF KC750 RDM diagnostic listing,
which is software documentation rather than an identified L0006 circuit set.
The conclusion remains limited to the copies checked, not a claim that no
L0006 schematic exists anywhere.

## Inventory

| File | PDF pages | SHA-256 |
| --- | ---: | --- |
| `0187_CMT098.MCX_750uCod.pdf` | 1427 | `f67b07718b5899a96900dec2ecc9a29005b8e72e04b709cd2c1c050f296369b6` |
| `AA-K410C-TE_VAX-11_750_Software_Installation_Guide_198212.pdf` | 99 | `9fb96dedc22852cc38a8142bfe537a047d49b71caee01791299f4c4e4c7d8ab7` |
| `EK-D5283-SG-002_VAX_750_Magic_Book_198311.pdf` | 177 | `9010072f8cbe27df6e4b7f0b77bdb44ded0c47bc242c4256cae805c4cf919768` |
| `EK-GA750-RM-001_VAX-11_750_Gate_Array_Chip_Reference_Manual_1981.pdf` | 403 | `c5780931a394215574163716d1cdeb33bc86de98dd973048f03f499b63491144` |
| `EK-KA750-TD-002_VAX_750_CPU_Technical_Description_198103.pdf` | 343 | `f0b10e470cd436e51114b498735b9cbcc757cd32bc5627addfc03c985ab7d36b` |
| `EK-MS750-TD-001_VAX-11_750_Memory_System_Technical_Description_198009.pdf` | 84 | `1067f7d819fa3065e13b6c2fcef7b907cbf5a35329879d4121ef042dee900496` |
| `EK-UI750-TD-001_VAX-11_750_Unibus_Interface_Technical_Description_198008.pdf` | 90 | `2e2598a9cc75b26d18156d6d46290f8ebaa6d43319bbd5112b58a2d3610b232d` |
| `Introduction_to_the_COMET_Microarchitecture_198003.pdf` | 122 | `a2f5f7e38389afc3eebbbf67d7081cc85bc8ae5e4c5dea172e6013aae7551a54` |
| `MP01024_KA750_Engineering_Drawings_198009.pdf` | 153 | `49e307950732fce09d495ff716efdc7c0721a1b57b87c05c1702302fdbb6ff42` |
| `MP01045_RH750_Engineering_Drawings_198102.pdf` | 46 | `ff3c51f5696c79ea488a860b8f25242adf541db8a5dd293ad56f11555087a9d9` |
| `MP01269_FP750_Engineering_Drawings_198112.pdf` | 42 | `379564555587c90daa5cf21f605c2488b4b7bfbc4d72c04d37c27c138d71c4c6` |
| `MP01377_750_System_Engineering_Drawings_198212.pdf` | 64 | `1b8c2b883cb7ff27a91b24e46399018466361dd62d8768071676b3232b0eb255` |
| `MP01390_750_PCS_Engineering_Drawings_198305.pdf` | 28 | `4d2043d613df55bf87c190b64a334b9f3e20bfa5923e1613150f6f8b6bd23010` |
| `MP01404_750_Engineering_Drawings_Memory_Controller_198206.pdf` | 50 | `56803daeb1311292a898f0ac01a05caf2cd122919cfbf3daccbd15d6a17f825c` |
| `MP01647_CI750_198307.pdf` | 235 | `9a8100609fbf4012797bbc02a9085a5d46107c5119a3678e2794905fb905c6b4` |
| `VAX-11_750_Level_II_Student_Workbook_1980.pdf` | 529 | `960f7430908909da4874476458624dcfca0c5d33f0e22f489d8472857d26d0c2` |
