"""Verify one uninterrupted ECKAA DI from the MIC prompt through its return."""
import argparse
import re
from pathlib import Path

TAPES = {1: ("DPM(L0002)", 0xE8), 2: ("MIC(L0003)", 0x92)}


def check(tape, text):
    module, last = TAPES[tape]
    text = text.replace("\r", "\n").replace("\x06", "").replace(r"\x06", "")
    starts = list(re.finditer(r"MIC>[ \t]*DI[ \t]*\n", text))
    if len(starts) != 1:
        raise ValueError("capture exactly one plain MIC>DI command")
    body, prompt, _ = text[starts[0].end():].partition("MIC>")
    if not prompt:
        raise ValueError("missing final MIC> prompt")
    if not re.search(r"ECKAA-V[\d.]+\s+" + re.escape(module) + r"-V[\d.]+", body):
        raise ValueError(f"missing {module} diagnostic banner")
    problem = re.search(r"[^\n]*(?:\?|HUNG|STOP|SKIPPED|NOT PRESENT|FAILED)[^\n]*", body)
    if problem:
        raise ValueError(problem.group().strip())
    run, end, after = body.partition("END OF PASS 01")
    if not end or after.strip():
        raise ValueError("missing or premature END OF PASS 01")
    markers = re.findall(r"(?<![0-9A-Z])([0-9A-F]{2}),", run)
    for n in range(1, last + 1):
        found = markers[n-1] if n <= len(markers) else "end"
        if found != f"{n:02X}":
            raise ValueError(f"expected test {n:02X}, found {found}")
    if len(markers) != last:
        raise ValueError("extra tests after the final marker")
    return f"{module} 01–{last:02X} complete ({last} markers)"


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("tape", type=int, choices=TAPES)
    parser.add_argument("log", type=Path)
    args = parser.parse_args()
    try:
        print(check(args.tape, args.log.read_bytes().decode("ascii", "replace")))
    except ValueError as exc:
        parser.error(str(exc))
