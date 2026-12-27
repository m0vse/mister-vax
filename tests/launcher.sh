#!/bin/sh
set -eu
export MISTER_ROOT="$(mktemp -d "$PWD/build/mgl.XXXXXXXX")"
dir=$MISTER_ROOT/games/VAX750
mkdir -p "$dir"
trap 'rm -f "$MISTER_ROOT/python3" "$MISTER_ROOT/picocom" "$dir/VMS CD.ISO" "$dir/bad.iso" "$dir/rm80.dsk" "$dir/alias.dsk" "$dir/rd54.dsk"; rmdir "$dir" "$MISTER_ROOT/games" "$MISTER_ROOT"' EXIT
python3 - "$dir" <<'PY'
import os, sys
os.chdir(sys.argv[1])
for name, length in (("VMS CD.ISO",650117120),("bad.iso",512),("rm80.dsk",124214272),("rd54.dsk",159334400)):
    with open(name, "xb") as f:
        f.truncate(length)
os.link("rm80.dsk", "alias.dsk")
PY
preview() { sh mister/ka750-ssh.sh show "$@"; }
preview - rd54.dsk "VMS CD.ISO" | grep -Fq 'index="4" path="'"$dir/VMS CD.ISO"'"'
if preview - "VMS CD.ISO" >/dev/null 2>&1; then exit 1; fi
if preview - - bad.iso >/dev/null 2>&1; then exit 1; fi
mixed=$(preview - rd54.dsk - rm80.dsk)
echo "$mixed" | grep -Fq 'index="1" path="'"$dir/rd54.dsk"'"'
echo "$mixed" | grep -Fq 'index="3" path="'"$dir/rm80.dsk"'"'
if echo "$mixed" | grep -q 'index="[02]"'; then exit 1; fi
if preview - - - rd54.dsk >/dev/null 2>&1; then exit 1; fi
if preview - - alias.dsk rm80.dsk >/dev/null 2>&1; then exit 1; fi
echo "PASS MGL DUA0/DBA0, skipped slots, geometry and duplicate image rejection"
python3 - <<'PY'
import re
import subprocess
import xml.etree.ElementTree as ET
from pathlib import Path

def launch(*options):
    return ET.fromstring(subprocess.check_output(
        ["sh", "mister/ka750-ssh.sh", "show", *options, "-", "rd54.dsk"]))

# Use the exact menu titles and values that Main matches in CONF_STR.
menu = {title: values.split(",") for title, values in re.findall(
    r'"(?:P1)?O\[[^\]]+\],([^,]+),([^;]+);"', Path("mister/VAX750.sv").read_text())}
plain = launch()
assert plain.findtext("rbf") == "_Computer/VAX750", "match the Zaparoo core name"
assert not plain.findall("option") and plain.find("reset") is None
for switch, title, choices in [
    ("--device", "Boot device", "A B C D"),
    ("--action", "Power-on action", "halt boot restart-halt restart-boot"),
    ("--key", "Key", "local secure off remote remote-secure"),
    ("--speed", "CPU speed", "max 1 2 3 4"),
    ("--fp750", "FP750 on reset", "installed absent"),
    ("--columns", "Console columns", "80 132"),
    ("--ram", "RAM on reset", "2 1 4 6 8 10 12 14"),
]:
    actual = []
    for arg in choices.split():
        doc = launch(switch, arg)
        option, = doc.findall("option")
        assert option.get("name") == title
        actual.append(option.get("value"))
    assert actual == menu[title], (switch, actual)

for key in ("local", "remote", "secure", "remote-secure", "off"):
    for action in ("halt", "boot", "restart-halt", "restart-boot"):
        doc = launch("--device", "C", "--action", action, "--key", key, "--columns", "132")
        assert len(doc.findall("option")) == 4
        if key in ("local", "remote") and action != "halt":
            assert doc[-2].tag == "file" and doc[-1].tag == "reset"
            assert doc[-1].get("delay") == "1" and len(doc.findall("reset")) == 1
        else:
            assert doc.find("reset") is None
PY
if preview --action boot - | grep -q "<reset"; then exit 1; fi
for switch in --device --action --key --columns --speed --fp750 --ram --unknown; do
    if preview "$switch" invalid - >/dev/null 2>&1; then exit 1; fi
    if preview "$switch" >/dev/null 2>&1; then exit 1; fi
done
echo "PASS launcher panel options match RTL menu, delayed reset and key interlocks"

# Stub both serial clients so the test cannot touch a real UART.
(
    for client in python3 picocom; do
        printf '%s\n' '#!/bin/sh' 'echo "${0##*/} $*"' >"$MISTER_ROOT/$client"
        chmod +x "$MISTER_ROOT/$client"
    done
    export PATH="$MISTER_ROOT:$PATH"
    console() { sh mister/ka750-ssh.sh console "$@"; }
    test "$(console)" = "python3 -I mister/ka750-paste.py"
    test "$(console --paste)" = "$(console)"
    test "$(console --raw)" = "picocom -b 115200 --flow n /dev/ttyS1"
    if console --raw --paste 2>/dev/null; then exit 1; fi
    echo "PASS paced console default, --paste alias and raw picocom"
)
