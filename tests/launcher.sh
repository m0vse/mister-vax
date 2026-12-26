#!/bin/sh
set -eu
export MISTER_ROOT="$(mktemp -d "$PWD/build/mgl.XXXXXXXX")"
dir=$MISTER_ROOT/games/VAX750
mkdir -p "$dir"
trap 'rm -f "$dir/rm80.dsk" "$dir/alias.dsk" "$dir/rd54.dsk"; rmdir "$dir" "$MISTER_ROOT/games" "$MISTER_ROOT"' EXIT
python3 - "$dir" <<'PY'
import os, sys
os.chdir(sys.argv[1])
for name, length in (("rm80.dsk",124214272),("rd54.dsk",159334400)):
    with open(name, "xb") as f:
        f.truncate(length)
os.link("rm80.dsk", "alias.dsk")
PY
preview() { sh mister/ka750-ssh.sh show "$@"; }
mixed=$(preview - rd54.dsk - rm80.dsk)
echo "$mixed" | grep -Fq 'index="1" path="'"$dir/rd54.dsk"'"'
echo "$mixed" | grep -Fq 'index="3" path="'"$dir/rm80.dsk"'"'
if echo "$mixed" | grep -q 'index="[02]"'; then exit 1; fi
if preview - - - rd54.dsk >/dev/null 2>&1; then exit 1; fi
if preview - - alias.dsk rm80.dsk >/dev/null 2>&1; then exit 1; fi
echo "PASS MGL DUA0/DBA0, skipped slots, geometry and duplicate image rejection"
