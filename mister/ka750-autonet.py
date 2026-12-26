"""Follow MiSTer Main's original RBF name, independent of launcher or MGL alias."""
import fcntl
import signal
import subprocess
import sys
import time
from pathlib import Path


def watch(root, namespace, script, interval=0.25):
    lock = root / "ka750-autonet.lock"
    stop = root / "ka750-autonet.stop"
    with lock.open("a") as handle:
        try:
            fcntl.flock(handle, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except BlockingIOError:
            return
        stop.unlink(missing_ok=True)
        child = None
        retry = 0
        try:
            while not stop.exists():
                try:
                    name = (root / "RBFNAME").read_bytes().strip()
                except FileNotFoundError:
                    name = b""
                if child is not None and child.poll() is not None:
                    child = None
                    retry = time.monotonic() + 1
                if name == b"VAX750":
                    # A manually started LAN or isolated TAP owns its own namespace.
                    if child is None and not namespace.exists() and time.monotonic() >= retry:
                        with (root / "ka750-lan.log").open("w") as log:
                            child = subprocess.Popen(["sh", str(script), "lan"],
                                                     stdout=log, stderr=subprocess.STDOUT)
                elif name:
                    retry = 0
                    if child is not None:
                        child.terminate()
                        child.wait()
                        child = None
                time.sleep(interval)
        finally:
            if child is not None and child.poll() is None:
                child.terminate()
                child.wait()


def main():
    root = Path("/tmp")
    if sys.argv[1:] == ["stop"]:
        (root / "ka750-autonet.stop").touch()
        with (root / "ka750-autonet.lock").open("a") as handle:
            fcntl.flock(handle, fcntl.LOCK_EX)
        return
    if sys.argv[1:] != ["start"]:
        raise SystemExit("Usage: ka750-autonet.py start|stop")
    signal.signal(signal.SIGTERM, lambda *_: sys.exit(0))
    watch(root, Path("/var/run/netns/ka750-ucx"), Path(__file__).with_name("ka750-net.sh"))


if __name__ == "__main__":
    main()
