# VAX MiSTer release preparation

The feed is pending hardware acceptance. The URL in downloader_vax.ini
will become usable when the first stable GitHub Release includes vax.json.zip.

## Acceptance before publication

- Record the tested RBF digest, source revision, build inputs, CI run,
  Quartus fitter and timing results. Retest any different release build.
- Capture EVKAA through EVKAE results including a clean 98-test EVKAC
  pass across both FP750 phases and operating system boot on the same RBF.
- Verify redistribution terms for embedded DEC firmware and microcode,
  the template and 8085 sources. Include corresponding source and notices.
- Stage versioned assets and a MiSTer Downloader database in a draft
  release. Use immutable asset URLs inside the database. Keep the latest
  stable database URL available on future releases for all machines.
- Test fresh installation and upgrade on a disposable MiSTer tree. Verify
  checksums, launcher permissions, menu discovery, tty2rpi, rollback and
  preservation of existing settings, cartridges, disks and user data.
- Publish the tested release and database together. Exclude OS and
  diagnostic media, private ROM files, personal settings and credentials.

## Installation after publication

Place downloader_vax.ini at the SD card root beside downloader.ini and
run Downloader or Update All. The intended 11/750 core location is
`_Computer/VAX750_YYYYMMDD.rbf`, with user media under `games/VAX750/`.
