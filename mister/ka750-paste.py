"""Paced SSH input for the KA750 console. No local echo or transcript."""
import fcntl
import os
import select
import sys
import termios
import time
import tty
from collections import deque


def bridge(keyboard, serial, screen, delay=0.010, line_delay=0.100):
    pending = deque()
    paused = escape = was_cr = False
    due = 0
    while True:
        timeout = max(0, due - time.monotonic()) if pending and not paused else None
        readable, _, _ = select.select([serial, keyboard], [], [], timeout)
        if serial in readable:
            data = os.read(serial, 4096)
            if not data:
                return
            out = bytearray()
            for c in data:
                if c in (17, 19):  # VMS XON/XOFF
                    paused = c == 19
                else:
                    out.append(c)
            while out:
                del out[:os.write(screen, out)]
        if keyboard in readable:
            data = os.read(keyboard, 4096)
            if not data:
                return
            for c in data:
                if escape:
                    escape = False
                    if c == 24:  # Ctrl-A Ctrl-X
                        return
                    if c != 1:
                        pending.append(1)
                elif c == 1:
                    escape = True
                    continue
                if c in (3, 25):  # Ctrl-C or Ctrl-Y cancels unsent paste
                    pending.clear()
                # An operator must be able to resume VMS output or
                # interrupt a command even while VMS has stopped input.
                # Keep ordinary paste bytes paused until the guest XON.
                if paused and c in (3, 17, 25):
                    os.write(serial, bytes([c]))
                    was_cr = False
                    continue
                if c != 10 or not was_cr:
                    pending.append(13 if c == 10 else c)
                was_cr = c == 13
        if pending and not paused and time.monotonic() >= due:
            c = pending.popleft()
            os.write(serial, bytes([c]))
            # Never catch up with a burst after a scheduling delay or XOFF.
            due = time.monotonic() + (line_delay if c == 13 else delay)


def main(port):
    fd = os.open(port, os.O_RDWR | os.O_NOCTTY)
    try:
        try:
            fcntl.flock(fd, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except BlockingIOError:
            sys.exit("Console busy. Exit picocom with Ctrl-A Ctrl-X first.")
        keyboard = termios.tcgetattr(0)
        original = termios.tcgetattr(fd)
        try:
            tty.setraw(fd, termios.TCSANOW)
            settings = termios.tcgetattr(fd)
            settings[2] = (settings[2] | termios.CLOCAL | termios.CREAD) & ~termios.CRTSCTS
            settings[4] = settings[5] = termios.B115200
            termios.tcsetattr(fd, termios.TCSANOW, settings)
            tty.setraw(0, termios.TCSANOW)
            os.write(1, b"Paced console. Ctrl-A Ctrl-X exits.\r\n")
            bridge(0, fd, 1)
        finally:
            termios.tcsetattr(0, termios.TCSANOW, keyboard)
            termios.tcsetattr(fd, termios.TCSANOW, original)
    finally:
        os.close(fd)


if __name__ == "__main__":
    main("/dev/ttyS1")
