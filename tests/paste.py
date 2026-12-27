"""Exercise the full SSH console bridge on isolated pseudo terminals."""
import os
import pty
import select
import subprocess
import sys
import termios
import time
from pathlib import Path


def read_exact(fd, expected):
    for c in expected:
        assert select.select([fd], [], [], 3)[0], "terminal timeout"
        assert os.read(fd, 1) == bytes([c])


keyboard, client = pty.openpty()
cpu, port = pty.openpty()
old = [termios.tcgetattr(fd) for fd in (client, port)]
script = Path(__file__).resolve().parent.parent / "mister" / "ka750-paste.py"
prog = "import runpy,sys;runpy.run_path(sys.argv[1])['main'](sys.argv[2], len(sys.argv) > 3)"
proc = subprocess.Popen([sys.executable, "-I", "-c", prog, str(script), os.ttyname(port)],
                        stdin=client, stdout=client)
try:
    read_exact(keyboard, b"Paced console. Ctrl-A Ctrl-X exits.\r\n")
    os.write(cpu, b"\x13Ready")
    read_exact(keyboard, b"Ready")
    os.write(keyboard, b"$! TEST\r\n$ SET NOON\n\x1a")
    assert not select.select([cpu], [], [], .15)[0], "ignored XOFF"
    start = time.monotonic()
    os.write(cpu, b"\x11")
    read_exact(cpu, b"$! TEST\r$ SET NOON\r\x1a")
    assert time.monotonic() - start >= .34, "unpaced paste"
    os.write(cpu, b"\x13Stopped")
    read_exact(keyboard, b"Stopped")
    os.write(keyboard, b"cancel me\x11\x19more\x03held")
    read_exact(cpu, b"\x11\x19\x03")
    assert not select.select([cpu], [], [], .15)[0], "control keys released paste"
    os.write(cpu, b"\x11")
    read_exact(cpu, b"held")
    os.write(keyboard, b"\x04\x01\x01")
    read_exact(cpu, b"\x04\x01")
    os.write(keyboard, b"\x01\x18")
    assert proc.wait(timeout=3) == 0
    for saved, fd in zip(old, (client, port)):
        restored = termios.tcgetattr(fd)
        # Darwin sets PENDIN on return to canonical input processing.
        restored[3] &= ~getattr(termios, "PENDIN", 0)
        assert restored == saved
    print("PASS paced paste, CR/LF, XOFF/XON, Ctrl-Z, Ctrl-D, exit and terminal restore")
finally:
    if proc.poll() is None:
        proc.kill()
        proc.wait()
    for fd in (keyboard, client, cpu, port):
        os.close(fd)

# No command should be sent to the wrong firmware prompt.
for success in (True, False):
    keyboard, client = pty.openpty()
    cpu, port = pty.openpty()
    proc = subprocess.Popen([sys.executable, "-I", "-c", prog, str(script),
                             os.ttyname(port), "--diag"], stdin=client, stdout=client)
    try:
        read_exact(keyboard, b"Paced console. Ctrl-A Ctrl-X exits.\r\n")
        read_exact(cpu, b"\x04")
        os.write(cpu, b"RD")
        assert not select.select([cpu], [], [], .1)[0]
        os.write(cpu, b"M> ")
        read_exact(cpu, b"TE/C\r")
        if success:
            os.write(cpu, b"TE/C\r\nMIC>")
            read_exact(cpu, b"DI\r")
        else:
            os.write(cpu, b"?TAPE ERROR\r\nRDM>")
            assert not select.select([cpu], [], [], .2)[0]
        os.write(keyboard, b"\x01\x18")
        assert proc.wait(timeout=3) == 0
    finally:
        if proc.poll() is None:
            proc.kill()
            proc.wait()
        for fd in (keyboard, client, cpu, port):
            os.close(fd)
print("PASS RDM and MIC serial prompts, tape failure and manual console exit")
