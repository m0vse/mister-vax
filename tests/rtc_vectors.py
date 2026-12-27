"""Compare the packed MiSTer RTC with VMS hundredths from January 1."""
from datetime import datetime
import subprocess
import sys

def run(*args):
    subprocess.run(["vvp", sys.argv[1], *args], check=True)

run("+unset")
for stamp in ("000101000000", "240229235959", "250301000000",
              "261227125725", "241231235959", "270101000000", "991231235959"):
    time = datetime.strptime("20" + stamp, "%Y%m%d%H%M%S")
    delta = time - datetime(time.year, 1, 1)
    value = 0x10000000 + int(delta.total_seconds()) * 100
    run("+stamp=40" + time.strftime("%w").zfill(2) + stamp, f"+expect={value:08x}")
