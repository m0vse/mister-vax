## Execute a program from RAM

Keep **Power-on action → Halt** and **Key switch → Local**. Start the VAX ROM
console, then type these commands, pressing Return after each:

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

The first three lines deposit `MOVL #12345678,R0; HALT; INCL R0; HALT`.
The next line clears R0 so the first instruction must change it.
`S 1000` starts it and should print `00001008  06`, then `>>>`. R0 should
examine as `12345678`. `C` continues after the first HALT and should print
`0000100B  06`; R0 should now be `12345679`.

Use `S` and `C`, rather than spelling out START and CONTINUE. Wait for `>>>`
before the next command. This verifies a small instruction subset; it is not
yet an operating-system boot test. **Core Reset (service)** recovers a stalled
session. Please report the commands and output if they differ from the above.
