"""Run the adapter with two sparse RD54s containing distinct last sectors."""
from pathlib import Path
import subprocess
import tempfile

with tempfile.TemporaryDirectory() as tmp:
    subprocess.run([
        "verilator", "--binary", "--timing", "-j", "4", "--top-module",
        "dual_disk_tb", "--Mdir", tmp, "-Wno-PINMISSING", "-Wno-WIDTH",
        "tests/mister_tb.sv", "tests/dual_disk_tb.sv", "models/ka750/ka750_disk.v",
    ], check=True)
    args = [Path(tmp) / "Vdual_disk_tb"]
    images = {}
    for unit, option in enumerate(("disk", "kit")):
        path = Path(tmp) / f"dua{unit}.dsk"
        sector = bytes(b for i in range(256) for b in (i, 0xD0 + unit))
        with path.open("xb") as image:
            image.seek(311199 * 512)
            image.write(sector)
        images[path] = sector
        args.append(f"+{option}={path}")
    subprocess.run(args, check=True)
    subprocess.run([*args, "+cdkit"], check=True)
    for path, sector in images.items():
        with path.open("rb") as image:
            image.seek(311199 * 512)
            if image.read() != sector:
                raise RuntimeError(f"modified host sector in {path}")
