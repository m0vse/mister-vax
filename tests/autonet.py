"""Exercise core changes without opening a network device."""
import runpy
import tempfile
import time
from pathlib import Path
from threading import Thread

watch = runpy.run_path("mister/ka750-autonet.py")["watch"]
with tempfile.TemporaryDirectory() as temp:
    root = Path(temp)
    name = root / "RBFNAME"
    ns = root / "namespace"
    stop = root / "ka750-autonet.stop"
    script = root / "fake.sh"
    events = root / "events"
    events.touch()
    script.write_text("""
        test "$1" = lan || exit 2
        cd "$(dirname "$0")"
        trap 'echo stop >>events; exit 0' TERM
        echo start >>events
        while [ ! -f fail ]; do sleep 0.02; done
        echo failed >>events
        exit 1
    """)

    def expect(lines):
        for _ in range(300):
            if events.read_text().split() == lines.split():
                return
            time.sleep(.01)
        raise AssertionError(events.read_text())

    def launch():
        thread = Thread(target=watch, args=(root, ns, script, .01), daemon=True)
        thread.start()
        return thread

    worker = launch()
    try:
        name.write_text("MENU")
        ns.touch()
        name.write_text("VAX750")
        time.sleep(.1)
        expect("")
        ns.unlink()
        expect("start")
        second = launch()
        second.join(1)
        assert not second.is_alive()
        name.write_text("DECAlphaStation200")
        expect("start stop")
        name.write_text("VAX750")
        expect("start stop start")
        (root / "fail").touch()
        expect("start stop start failed")
        (root / "fail").unlink()
        expect("start stop start failed start")
    finally:
        stop.touch()
        worker.join(2)
    assert not worker.is_alive()
    expect("start stop start failed start stop")
print("PASS VAX750 LAN launch, manual coexistence, duplicate start, switch, retry and stop")
