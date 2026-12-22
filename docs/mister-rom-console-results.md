# MiSTer hardware test report

Image: `@REVISION@`
MiSTer version:
Display/connection:
Keyboard:
SDRAM accessory:

| Check | Actual result |
| --- | --- |
| Panel stays above terminal | |
| Start VAX ROM console prints `00000000 03` and `>>>` | |
| `D/G 0 12345678`, `E/G 0` returns `12345678` | |
| `D/G 1 89ABCDEF`, `E/G 1` returns `89ABCDEF` | |
| A subsequent `E/G 0` still returns `12345678` | |
| Backspace / Ctrl-U line editing works | |
| Text scrolls while panel stays visible | |
| Service Reset returns to hardware status | |
| Restart console gives another prompt | |
| Run CPU smoke tests gives PASS / 54 / WH 0000FFFF | |
| Panel Reset works in Local and is inhibited in Secure | |
| Off extinguishes POWER and holds CPU reset | |

Last output / lamps if a test failed:
