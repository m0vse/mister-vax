from tools.check_di import check

for tape, name, last in [(1, "DPM(L0002)-V09.01", 232), (2, "MIC(L0003)-V07.03", 146)]:
    markers = "".join(f"{n:02X}," for n in range(1, last + 1))
    log = f"MIC>DI\r\nECKAA-V08.05  {name}\r\n{markers}\r\nEND OF PASS 01\r\nMIC>"
    check(tape, log.replace("7C,", "7C,\x06\r\n"))
    check(tape, log.replace("68,", r"68,\x06"))
    if tape == 2:
        check(tape, log.replace("92,", "92,\r\nWCS NOT INSTALLED"))
    for bad in [log[:-1], log + log, log.replace("DI", "DI TE:01 FF"),
                log.replace("68,", ""), log.replace("61,", "61,61,"),
                log.replace("01,", "02,"),
                log.replace("END OF PASS 01", ""), log.replace(name, "WRONG"),
                *(log.replace("02,", "02,\n" + msg + "\n") for msg in
                  ["?ERROR: 0088", "M CLOCK HUNG", "TEST SKIPPED", "FPA NOT PRESENT"])]:
        try:
            check(tape, bad)
        except ValueError:
            continue
        raise AssertionError("invalid DI accepted")
print("PASS uninterrupted DI transcript checks")
