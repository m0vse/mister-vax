#!/bin/sh
# Run at the repository root. Only the local ROM file goes on the SD card.
set -eu
rev=d6324f239f43d3b357ddcd82326e10533e32af6e
git -C "$1" cat-file -e "$rev^{commit}"
python3 -B tools/check_ka42a.py >&2
python3 -B tools/check_ka42a.py --rzrz >&2
out=$(mktemp -d build/cvax-board.XXXXXXXX)
git -C "$1" archive "$rev" sys rtl/pll rtl/pll.qip rtl/pll.v Template.qsf Template.sdc LICENSE >"$out/template.tar"
tar xf "$out/template.tar" -C "$out"
mv "$out/Template.qsf" "$out/VAXstation.qsf"
echo 'PROJECT_REVISION = "VAXstation"' >"$out/VAXstation.qpf"
python3 -B tools/machine.py vaxstation-3100-m30 > "$out/ka42.sources"
while IFS= read -r source; do
    cp "$source" "$out/rtl/"
done < "$out/ka42.sources"
cp mister/deuna_ddr.sv mister/deuna_mailbox.sv mister/ka42/*.sv mister/keyboard.sv models/ka750/ka750_receiver.v "$out/"
cp mister/clocks.v "$out/rtl/pll.v"
python3 mister/font.py "$out/glyph.hex"
cp build/cvax/cvax2.hex "$out/"
python3 - "$out" <<'PY'
from pathlib import Path
import sys
root=Path('build/ka42a')
rom=(root/'ka42a_orig.bin').read_bytes()
(root/'VAXstation.rom').write_bytes(rom+(root/'ka420_rzrz.bin').read_bytes())
(Path(sys.argv[1])/'vectors.hex').write_text(''.join(f'{int.from_bytes(rom[i:i+2],"little")&1023:03x}\n' for i in range(32,64,4)))
PY
(cd "$out"; {
    echo 'set_global_assignment -name SDC_FILE Template.sdc'
    for file in rtl/*.v *.v *.sv; do
        [ "$file" = rtl/pll.v ] && continue
        echo "set_global_assignment -name SYSTEMVERILOG_FILE $file"
    done
} >files.qip)
if [ "${KA42_SPX:-0}" = 1 ]; then
    [ "${KA42_GPX:-0}" = 0 ] || { echo "Slot one accepts only one colour card" >&2; exit 1; }
    python3 -B tools/check_ka42a.py --spx >&2
    cat build/ka42a/VAXstation.rom build/ka42a/ka4xx_spx.bin >build/ka42a/VAXstationSPX.rom
    sed 's/60.000000 MHz/100.000000 MHz/' mister/clocks.v >"$out/rtl/pll.v"
    echo >>"$out/VAXstation.qsf"
    echo 'set_global_assignment -name VERILOG_MACRO "KA42_SPX_DDR=1"' >>"$out/VAXstation.qsf"
    echo 'set_global_assignment -name VERILOG_MACRO "KA42_SPX_VIDEO=1"' >>"$out/VAXstation.qsf"
elif [ "${KA42_GPX:-0}" = 1 ]; then
    python3 -B tools/check_ka42a.py --gpx >&2
    cat build/ka42a/VAXstation.rom build/ka42a/ka4xx_8pln.bin >build/ka42a/VAXstationGPX.rom
    echo >>"$out/VAXstation.qsf"
    echo 'set_global_assignment -name VERILOG_MACRO "KA42_GPX=1"' >>"$out/VAXstation.qsf"
fi
echo "$out"
