# KA750 local engineering reference library

The reference library prepared for the independent KA750 implementation is
stored in the workspace under `downloads/`. It includes the 16 previously
supplied Bitsavers PDFs and 71 additional original documentation files.
The [file manifest](ka750-reference-manifest.tsv) records the local path,
source URL, file size, PDF page count and SHA-256 of every preserved file.

## Holdings

| Subject | Local folder | Main references |
| --- | --- | --- |
| CPU microarchitecture | `downloads/bitsavers/750/` | KA750 CPU Technical Description, COMET gate-array reference, COMET microarchitecture, CMT098 complete microcode listing, Magic Book, Level II student workbook |
| Hardware schematics | `downloads/bitsavers/750/` and `downloads/ka750/references/` | MP01024 September 1980, August 1983 and April 1985 CPU prints, PCS, RH750, FP750, memory controller, CI750, system and backplane prints |
| Memory and UBI | `downloads/bitsavers/750/` | EK-MS750-TD-001, EK-UI750-TD-001 |
| Microassembler and hardware revisions | `downloads/ka750/references/` | AA-H531A-TE MICRO2 User's Guide, K-RM-1175X Rev A revision matrix |
| Custom gate arrays | `downloads/ka750/references/gate-arrays/` | All 29 available individual DEC gate-array reference PDFs, including the DPM, MIC, UBI, memory and Massbus devices |
| VAX architecture | `downloads/ka750/references/` | 1977 architecture handbook, 1982 architecture reference, 1987 architecture reference and 1990 DEC STD 32 |
| Firmware and diagnostics listings | `downloads/ka750/references/diagnostics/` | EC0AD and ECVMB boot code, ECKAA monitor, ECKAB DPM, ECKAC MIC, ECKAF RDM, ECKAL cache/TB, ECKAM memory, ECKAX CPU exerciser, ECCAA Massbus, ECCBA UNIBUS, ECSAA diagnostic supervisor |
| Diagnostic documentation | `downloads/ka750/references/` | 1979 VAX Diagnostic Design Guide, 1989 Diagnostic Supervisor User's Guide and 1986 diagnostic index |
| Component datasheets | `downloads/ka750/references/components/` | National and Fairchild memory databooks, SN74S182, 74S/LS189, Intel 8080/8085 programming manual and 8251A UART |

The diagnostic archive includes the black-and-white PDF and scan metadata for
each of the 12 listings. The diagnostic revisions should be compared with the
versions of the executable test cartridges when interpreting discrepancies.
The higher-resolution grayscale scans remain available at the archive if a
particular drawing or listing proves difficult to read.

## Integrity and retention

All 73 PDFs were readable by `pdfinfo`; together they contain 16,832 pages.
The 87 files total 857,548,363 bytes. The 16 existing PDF hashes match the
[previous Bitsavers inventory](bitsavers-750-reference.md).

Verify the entire local collection from the repository root with:

```sh
awk -F '\t' 'NR > 1 { print $1 "  " $4 }' docs/ka750-reference-manifest.tsv | shasum -a 256 -c
```

The PDF and text copies remain in the existing git-ignored `downloads/`
directory. Include both reference folders when backing up or migrating the
workspace. The tracked manifest records where the original copies came from.

Original control-store ROM and executable diagnostic media are covered by the
existing [firmware recovery notes](firmware-recovery.md) and firmware manifests.
Keep those alongside the engineering references for replacement-core verification.

## Remaining reference gap

The original L0006 RDM circuit print set is still unlocated, as documented in
the [Bitsavers sheet-index investigation](bitsavers-750-reference.md#mp01024--mp01377-sheet-index-check).
The workbook, RDM diagnostic listing and retained engineering findings provide
partial coverage. The RDM is an optional subsystem outside the initial KA750
CPU replacement. The base CPU reference library is sufficient to begin the
independent implementation, with additional evidence to be sought if a specific
chip or hardware revision proves inadequately documented.
