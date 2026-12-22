# MiSTer VAX-11/750 hardware test results

- Image revision: `@REVISION@`
- Date:
- MiSTer software version:
- DE10-Nano / SDRAM module:
- HDMI / analog video and display:
- Keyboard/controller:
- Saved core settings or configuration changes:
- Checksum verification:

Record actual values; use `not tested` for an unfinished check.

| CPU file | WH byte 0 | Byte 1 | Byte 2 | Byte 3 | Stopped bit 7 | Pointer | Trace low/high | ERROR |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| aaaaaaaa | | | | | | | | |
| 55555555 | | | | | | | | |
| 33333333 | | | | | | | | |
| 0f0f0f0f | | | | | | | | |
| 00ff00ff | | | | | | | | |
| 0000ffff | | | | | | | | |

| Front-panel check | Observed result |
| --- | --- |
| A/B/C/D selection highlight | |
| All power-on action highlights | |
| Local Panel Reset clears AA to 00 | |
| Secure Panel Reset preserves AA | |
| Secure service Reset clears AA to 00 | |
| Remote lamp and unlocked Panel Reset | |
| Remote-Secure lamp and locked Panel Reset | |
| Off extinguishes POWER, holds guest reset, retains video/OSD | |
| Return to Local and repeat a CPU test | |

Photos, unexpected behavior, exact file/action sequence and retry result:
