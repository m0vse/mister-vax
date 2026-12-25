#!/bin/sh
# MiSTer Linux. Use paths relative to games/VAX750. Each launch reloads
# the FPGA. Use F12 to change an image without restarting the processor.
set -eu
root=${MISTER_ROOT:-/media/fat}
games=$root/games/VAX750
case "${1:-}" in
    console) exec picocom -b 115200 --flow n /dev/ttyS1 ;;
    start|show) ;;
    *) echo "usage: $0 start|show [cartridge|- [DUA0|- [DUA1|-]]] or console" >&2; exit 2 ;;
esac
[ "$#" -le 4 ] || exit 2
action=$1
shift
tape=${1:-Cartridges/console/CON03.TAP}
disk0=${2:--}
disk1=${3:--}
if [ "$disk0" != - ] && [ "$disk1" != - ] && [ "$games/$disk0" -ef "$games/$disk1" ]; then
    echo "Select different images for DUA0 and DUA1" >&2; exit 1
fi
# MiSTer Main resolves the highest VAX750-DEC_*.rbf in this directory.
# Keep the diagnostic VAX750_*.rbf series independent.
found=0
for file in "$root"/_Computer/VAX750-DEC_*.rbf; do
    if [ -s "$file" ]; then found=1; fi
done
if [ "$action" = start ] && [ "$found" != 1 ]; then echo "Missing VAX750-DEC RBF" >&2; exit 1; fi
slot() {
    [ "$2" != - ] || return 0
    case "/$2/" in
        *"/../"*|*"//"*|*[!a-zA-Z0-9_./\ -]*) echo "Invalid media path" >&2; exit 1 ;;
    esac
    path="$games/$2"
    if [ ! -f "$path" ] || [ ! -r "$path" ]; then echo "Cannot read $path" >&2; exit 1; fi
    bytes=$(stat -c %s "$path")
    if [ "$1" = 0 ]; then
        [ "$bytes" = 262144 ] || { echo "Expected a 256 KiB TU58 image" >&2; exit 1; }
    else
        [ "$bytes" -gt 0 ] && [ $((bytes%512)) = 0 ] || { echo "Expected a raw sector image" >&2; exit 1; }
    fi
    printf '  <file delay="2" type="s" index="%s" path="%s"/>\n' "$1" "$2"
}
launcher() {
    echo '<mistergamedescription>'
    echo '  <rbf>_Computer/VAX750-DEC</rbf>'
    slot 0 "$tape"
    slot 1 "$disk0"
    slot 2 "$disk1"
    echo '</mistergamedescription>'
}
if [ "$action" = show ]; then launcher; exit; fi
[ -p /dev/MiSTer_cmd ] || { echo "MiSTer command FIFO unavailable" >&2; exit 1; }
mgl=$root/Scripts/KA750-Remote.mgl
tmp=$(mktemp "$root/Scripts/KA750-Remote.XXXXXXXX")
trap 'unlink "$tmp"' EXIT
launcher >"$tmp"
mv "$tmp" "$mgl"
trap - EXIT
printf 'load_core %s\n' "$mgl" >/dev/MiSTer_cmd
