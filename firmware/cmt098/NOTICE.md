# VAX-11/750 microcode revision 98

This directory publishes only the attribution and a checksum manifest.
A normal clone has no `source/` directory. The project's automated
tests run without this optional snapshot.

**Original microcode © Digital Equipment Corporation (DEC).**

This is a project attribution. No verbatim DEC copyright notice or
copyright year was identified in the nine files. The CMT098.MCX listing
is dated 28 November 1983. That date identifies the listing only.

Peter Bosch transcribed source from the DEC listing in the separate
comet-microcode project. The local snapshot preserves the source files
and their individual author and revision credits unchanged.

| Provenance | Identifier |
| --- | --- |
| Source repository | peterbjornx/comet-microcode |
| Snapshot commit | `a7ecc7e7039bf79a49f89706b545096a5fadac19` |
| Git tree | `bde0cf09cba35f26c851e4f447ef91548328fb5a` |

The nine files in the local `source/` directory are a partial transcription.
They do not include the 6,144-word base ROM image or the TU58 patch
payload. No licence
for public redistribution of this snapshot was found. The manifest and
this notice are tracked separately from the local files.

## Optional local verification

If you already have the nine transcription files at the revision above,
place them directly in `firmware/cmt098/source/`. From the repository
root, run the following to compare them with the manifest.

```sh
cd firmware/cmt098 && shasum -a 256 -c SHA256SUMS
```
