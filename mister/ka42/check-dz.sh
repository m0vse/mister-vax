#!/bin/sh
# Read-only MiSTer check after KA42-A V1.3 diskless power-up with 16 MiB.
# Only use at the console. DDR contents may be stale before TEST C runs.
set -eu
case ${1-} in
    local) expected=1 ;;
    serial) expected=16385 ;;
    *) echo "Usage: sh check-dz.sh local|serial" >&2; exit 2 ;;
esac
if [ "$(cat /tmp/CORENAME)" != VAXstation ]; then
    echo "Expected VAXstation on MiSTer" >&2
    exit 1
fi

# Host DDR starts at 0x30000000. Check the firmware table pointer and
# length before decoding the unaligned longwords as pairs of halfwords.
pointer=$(devmem 0x30ffe3c4 32)
count=$(devmem 0x30ffe3c8 32)
if [ "$((pointer))" -ne $((0xffdf06)) ] || [ "$((count))" -ne 6 ]; then
    echo "No V1.3 DZ table at the expected address" >&2
    exit 1
fi
summary=$(devmem 0x30ffe3c0 32)
printf 'DZ %08X\n' "$((summary))"
rc=0
[ "$((summary))" -eq "$expected" ] || rc=1
for line in 0 1 2 3; do
    addr=$((0x30ffdf06 + 4 * line))
    lo=$(devmem "$addr" 16)
    hi=$(devmem "$((addr+2))" 16)
    printf 'Line %d %04X%04X\n' "$line" "$((hi))" "$((lo))"
    want=1
    if [ "$line" -eq 3 ]; then want=$expected; fi
    [ "$((hi))" -eq 0 ] && [ "$((lo))" -eq "$want" ] || rc=1
done
if [ "$1" = local ]; then
    for device in LK201 VSXXX; do
        case $device in
            LK201) addr=$((0x30ffdf16)); want=1 ;;
            VSXXX) addr=$((0x30ffdf1a)); want=$((0x12a0)) ;;
        esac
        lo=$(devmem "$addr" 16)
        hi=$(devmem "$((addr+2))" 16)
        printf '%s %04X%04X\n' "$device" "$((hi))" "$((lo))"
        [ "$((hi))" -eq 0 ] && [ "$((lo))" -eq "$want" ] || rc=1
    done
fi
exit "$rc"
