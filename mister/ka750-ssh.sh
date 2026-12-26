#!/bin/sh
# MiSTer Linux. Use paths relative to games/VAX750. Each launch reloads
# the FPGA. Use F12 to change an image without restarting the processor.
set -eu
root=${MISTER_ROOT:-/media/fat}
# MGL relative paths depend on Main's core home directory. Use absolute
# paths for the checked files.
case "$root" in
    /*) ;;
    *) root="$PWD/$root" ;;
esac
games=$root/games/VAX750
usage() {
    cat <<EOF
$0 status
$0 console [--paste|--raw]  (paced by default)
$0 start|show [options] [cartridge|- [DUA0|- [DUA1|- [DBA0|-]]]]
  DUA1 accepts a read-only .iso or a disk image.
  --device A|B|C|D
  --action halt|boot|restart-halt|restart-boot
  --key local|secure|off|remote|remote-secure
  --columns 80|132
  --speed 1|2|3|4|max
  --fp750 installed|absent
  --ram 1|2|4|6|8|10|12|14
EOF
}
invalid() { usage >&2; exit 2; }
case "${1:-}" in
    status)
        [ "$#" = 1 ] || invalid
        exec "$(dirname "$0")/ka750-tap" --cpu ;;
    console)
        case "$#:${2:-}" in
            2:--raw) exec picocom -b 115200 --flow n /dev/ttyS1 ;;
            1:|2:--paste) exec python3 -I "$(dirname "$0")/ka750-paste.py" ;;
            *) invalid ;;
        esac ;;

    start|show) ;;
    -h|--help) usage; exit ;;
    *) invalid ;;
esac
action=$1
shift
device= power= key= columns= speed= fp750= ram=
while [ "$#" -gt 0 ]; do
    case "$1" in
        --) shift; break ;;
        --*) [ "$#" -ge 2 ] || invalid ;;
        *) break ;;
    esac
    case "$1:$2" in
        --device:[ABCD]) device=$2 ;;
        --action:halt) power=Halt ;;
        --action:boot) power=Boot ;;
        --action:restart-halt) power="Restart then Halt" ;;
        --action:restart-boot) power="Restart then Boot" ;;
        --key:local) key=Local ;;
        --key:secure) key=Secure ;;
        --key:off) key=Off ;;
        --key:remote) key=Remote ;;
        --key:remote-secure) key="Remote Secure" ;;
        --columns:80|--columns:132) columns=$2 ;;
        --speed:max) speed=Max ;;
        --fp750:installed) fp750=Installed ;;
        --fp750:absent) fp750=Absent ;;
        --speed:[1-4]) speed="${2}x" ;;
        --ram:[12468]|--ram:10|--ram:12|--ram:14) ram="$2 MB" ;;
        *) invalid ;;
    esac
    shift 2
done
[ "$#" -le 4 ] || invalid
tape=${1:-Cartridges/console/CON03.TAP}
disk0=${2:--}
disk1=${3:--}
mba=${4:--}
if [ "$mba" != - ]; then
    for other in "$disk0" "$disk1"; do
        if [ "$other" != - ] && [ "$games/$other" -ef "$games/$mba" ]; then
            echo "DBA0 cannot share a disk with DUA0 or DUA1" >&2; exit 1
        fi
    done
fi
if [ "$disk0" != - ] && [ "$disk1" != - ] && [ "$games/$disk0" -ef "$games/$disk1" ]; then
    echo "Select different images for DUA0 and DUA1" >&2; exit 1
fi
# MiSTer Main resolves the highest VAX750_*.rbf in this directory.
# Keep the diagnostic KA750Diag_*.rbf series independent.
found=0
for file in "$root"/_Computer/VAX750_*.rbf; do
    if [ -s "$file" ]; then found=1; fi
done
if [ "$action" = start ] && [ "$found" != 1 ]; then echo "Missing VAX750 RBF" >&2; exit 1; fi
slot() {
    [ "$2" != - ] || return 0
    case "/$2/" in
        *"/../"*|*"//"*|*[!a-zA-Z0-9_./\ -]*) echo "Invalid media path" >&2; exit 1 ;;
    esac
    index=$1
    case "$2" in
        *.[iI][sS][oO])
            [ "$index" = 2 ] || { echo "Use DUA1 for a read-only ISO" >&2; exit 1; }
            index=4 ;;
    esac
    path="$games/$2"
    if [ ! -f "$path" ] || [ ! -r "$path" ]; then echo "Cannot read $path" >&2; exit 1; fi
    bytes=$(stat -c %s "$path" 2>/dev/null || stat -f %z "$path")
    if [ "$1" = 0 ]; then
        [ "$bytes" = 262144 ] || { echo "Expected a 256 KiB TU58 image" >&2; exit 1; }
    elif [ "$index" = 4 ]; then
        [ "$bytes" -gt 0 ] && [ $((bytes%2048)) = 0 ] || { echo "Expected 2048-byte CD sectors" >&2; exit 1; }
    elif [ "$1" = 3 ]; then
        case "$bytes" in
            67420160|87960576|124214272|174423040|256196608|516096000) ;;
            *) echo "DBA0 requires a raw RM03, RP04, RM80, RP06, RM05 or RP07 image" >&2; exit 1 ;;
        esac
    else
        [ "$bytes" -gt 0 ] && [ $((bytes%512)) = 0 ] || { echo "Expected a raw sector image" >&2; exit 1; }
    fi
    printf '  <file delay="2" type="s" index="%s" path="%s"/>\n' "$index" "$path"
}
option() {
    [ -n "$2" ] || return 0
    printf '  <option name="%s" value="%s"/>\n' "$1" "$2"
}
launcher() {
    echo '<mistergamedescription>'
    echo '  <rbf>_Computer/VAX750</rbf>'
    option "Boot device" "$device"
    option "Power-on action" "$power"
    option "Key" "$key"
    option "Console columns" "$columns"
    option "CPU speed" "$speed"
    option "FP750 on reset" "$fp750"
    option "RAM on reset" "$ram"
    slot 0 "$tape"
    slot 1 "$disk0"
    slot 2 "$disk1"
    slot 3 "$mba"
    # Main applies options before file loads. Pulse BUTTON2 once after
    # the images arrive for an explicit boot or restart on an unlocked CPU.
    if [ "$tape:$disk0:$disk1:$mba" != "-:-:-:-" ]; then
        case "$power:$key" in
            :*|Halt:*|*:Off|*:Secure|*:"Remote Secure") ;;
            *) echo '  <reset delay="1"/>' ;;
        esac
    fi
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
