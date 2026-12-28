#!/bin/sh
# Run from the repository root. Keep firmware and generated projects private.
set -eu
if [ "$#" != 3 ]; then
    echo "usage: sh mister/prepare.sh TEMPLATE CMT098.rows DD.bin" >&2
    exit 2
fi
rev=d6324f239f43d3b357ddcd82326e10533e32af6e
git -C "$1" cat-file -e "$rev^{commit}"
out=$(mktemp -d build/vax750.XXXXXXXX)
git -C "$1" archive "$rev" sys rtl/pll rtl/pll.qip rtl/pll.v Template.qsf Template.sdc LICENSE >"$out/template.tar"
tar xf "$out/template.tar" -C "$out"
mv "$out/Template.qsf" "$out/VAX750.qsf"
echo 'PROJECT_REVISION = "VAX750"' >"$out/VAX750.qpf"
mkdir -p "$out/rtl/ka750"
python3 -B tools/machine.py vax-11-750 > "$out/ka750.sources"
while IFS= read -r source; do
    cp "$source" "$out/rtl/ka750/"
done < "$out/ka750.sources"
if [ -n "${KA750_RDM_DIR:-}" ]; then
    python3 -I mister/rdm_inputs.py "$KA750_RDM_DIR" "$out"
fi
if [ -n "${KA750_PCS_TAPE:-}" ]; then
    python3 -I mister/pcs_image.py "$KA750_PCS_TAPE" "$out"
    echo >>"$out/VAX750.qsf"
    echo 'set_global_assignment -name VERILOG_MACRO "KA750_PCS_INIT=1"' >>"$out/VAX750.qsf"
fi
cp mister/clocks.v "$out/rtl/pll.v"
cp mister/*.sv "$out/"
python3 mister/font.py "$out/glyph.hex"
python3 mister/panel.py "$out/panel.hex"
case "${KA750_STORE_FORMAT:-listing}" in
    listing) python3 tools/cmt098.py --board "$2" >"$out/store.hex" ;;
    composite)
        python3 tools/cmt098.py --board --fill-prom "${KA750_FILL_PROM:?set KA750_FILL_PROM to the base PROM}" "$2" >"$out/store.hex" ;;
    prom) python3 tools/cmt098.py --prom "$2" >"$out/store.hex" ;;
    *) echo 'KA750_STORE_FORMAT must be listing, composite or prom' >&2; exit 2 ;;
esac
case "${KA750_FP_ARITH:-0}" in
    0) ;;
    1) python3 tools/check_fp_store.py "$out/store.hex"
       echo >>"$out/VAX750.qsf"
       echo 'set_global_assignment -name VERILOG_MACRO "KA750_FP_ARITH=1"' >>"$out/VAX750.qsf" ;;
    *) echo 'KA750_FP_ARITH must be 0 or 1' >&2; exit 2 ;;
esac
case "${KA750_DEUNA:-0}" in
    0) ;;
    1) echo >>"$out/VAX750.qsf"
       echo 'set_global_assignment -name VERILOG_MACRO "KA750_DEUNA=1"' >>"$out/VAX750.qsf" ;;
    *) echo 'KA750_DEUNA must be 0 or 1' >&2; exit 2 ;;
esac
python3 tools/split_store.py "$out/store.hex"
python3 - "$out" "$3" <<'PY'
import hashlib,sys
from pathlib import Path
root=Path(sys.argv[1])
rom=Path(sys.argv[2]).read_bytes()
if hashlib.sha256(rom).hexdigest()!='96826df422d9f8232db6ef8dba7b8c1ce2c782c1280a623957199c6b2dc73ba0':
    raise SystemExit("Expected 1 KiB KA750 DD bootstrap used by the full ROM test")
with (root/'dd.hex').open('w') as f:
    for i in range(0,1024,8):
        print(rom[i:i+8][::-1].hex(),file=f)
# Unrecovered addresses must fault deterministically on the board.
for bank in root.glob("store.hex.?"):
    bank.write_text(bank.read_text().replace('x'*20,'0'*20))
PY
(cd "$out"; {
    echo 'set_global_assignment -name SDC_FILE Template.sdc'
    for file in rtl/ka750/*.v *.sv; do
        echo "set_global_assignment -name SYSTEMVERILOG_FILE $file"
    done
} >files.qip)
echo "$out"
