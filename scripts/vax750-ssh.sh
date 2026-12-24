#!/bin/bash
# MiSTer Linux. Call over ssh -tt for an interactive console.
set -eu
root=${VAX_ROOT:-/media/fat}
fifo=${VAX_FIFO:-/dev/MiSTer_cmd}
port=${VAX_PORT:-/dev/ttyS1}
rbf=${VAX_RBF:-}
games=$root/games/VAX750/Cartridges
disks=$root/games/VAX750/Disks
# Persistent targets must never be served from the read-only image cache.
targets=$root/VAX750/Disks
die() { echo "$*" >&2; exit 1; }
# CIFS mode bits may advertise write access even when the server denies
# Main's O_RDWR open. Probe without truncation or any data transfer.
can_open_rw() {
    [[ -f $1 && ! -L $1 ]] && (exec 8<>"$1") 2>/dev/null
}
pack_dir() {
    target_name "$1"
    if [[ -f $targets/$1 ]]; then
        [[ ! -f $disks/$1 ]] || die "Ambiguous local and shared pack name $1"
        printf '%s\n' "$targets"
    else
        printf '%s\n' "$disks"
    fi
}
mounted_path() {
    local source=$1 mode=${VAX_MEDIA_CACHE:-auto} fs sum dir target tmp
    case $mode in
        auto)
            fs=$(stat -f -c %T "$source" 2>/dev/null || true)
            case $fs in smb*|cifs*) ;; *) printf '%s\n' "$source"; return ;; esac
            if can_open_rw "$source"; then printf '%s\n' "$source"; return; fi ;;
        off) printf '%s\n' "$source"; return ;;
        on) ;;
        *) die "Expected VAX_MEDIA_CACHE=auto, on or off" ;;
    esac
    sum=$(sha256sum "$source") || die "Cannot hash $source"
    sum=${sum%% *}
    dir=$root/.vax750-cache/$sum
    target=$dir/${source##*/}
    mkdir -p "$dir" || die "Cannot create local media cache"
    if [[ ! -f $target ]]; then
        tmp=$(mktemp "$dir/.copy.XXXXXX") || die "Cannot create cache file"
        if ! cp "$source" "$tmp" || ! echo "$sum  $tmp" | sha256sum -c - >/dev/null; then
            rm -f "$tmp"
            die "Failed to cache $source"
        fi
        mv -n "$tmp" "$target" || die "Cannot install snapshot"
    fi
    echo "$sum  $target" | sha256sum -c - >/dev/null || die "Corrupt image cache: $target"
    printf '%s\n' "$target"
}
core() {
    local candidate
    if [[ -z $rbf ]]; then
        shopt -s nocaseglob nullglob
        for candidate in "$root"/_Computer/VAX750{,_*}.rbf; do
            [[ -f $candidate && -s $candidate ]] || continue
            if [[ -z $rbf || $candidate -nt $root/$rbf ||
                  ( ! $root/$rbf -nt $candidate && ${candidate##*/} > ${rbf##*/} ) ]]; then
                rbf=_Computer/${candidate##*/}
            fi
        done
        [[ -n $rbf ]] || die "No VAX750 RBF under $root/_Computer. Check the CIFS mount."
    fi
    [[ $rbf =~ ^_Computer/[a-zA-Z0-9_.-]+\.[rR][bB][fF]$ && -s "$root/$rbf" ]] || die "Missing core $root/$rbf"
    echo "Selected $rbf" >&2
}
load() {
    [[ -p $fifo ]] || die "MiSTer command FIFO unavailable"
    timeout 5 bash -c 'printf "load_core %s\n" "$1" > "$2"' sh "$1" "$fifo" || die "MiSTer did not accept the load command"
}
cartridge() {
    local name=$1 d
    local matches=()
    [[ $name =~ ^[[:alnum:]_.-]+$ ]] || die "Specify a cartridge filename"
    case $name in *.[Tt][Aa][Pp]|*.[Bb][Ii][Nn]) ;; *) die "Expected a TU58 .tap or .bin" ;; esac
    matches=()
    for d in "$games" "$games/console" "$games/diagnostics"; do
        if [[ -f $d/$name ]]; then matches+=("$d/$name"); fi
    done
    [[ ${#matches[@]} == 1 ]] || die "Cartridge missing or ambiguous: $name"
    image=${matches[0]}
    [[ $(wc -c < "$image") -eq 262144 ]] || die "Expected a 256 KiB TU58 cartridge"
}
# A live S0 image has two 256 KiB banks. Publish the new bank only after
# verifying its bytes. Main keeps the same open file across media changes.
slot_dir=$root/.vax750-cache
slot_file=$slot_dir/live.tap
lock_slot() {
    mkdir -p "$slot_dir"
    exec 9>"$slot_dir/live.lock"
    flock -n 9 || die "Another cartridge operation is in progress"
}
publish() {
    local target=$1 selector=$2 offset=0
    if [[ $selector != - ]]; then
        if [[ $selector == B ]]; then offset=512; fi
        dd if="$image" of="$target" bs=512 seek=$offset conv=notrunc 2>/dev/null
        dd if="$target" bs=512 skip=$offset count=512 2>/dev/null | cmp -s "$image" - || die "Cartridge verification failed"
    fi
    printf '750%s' "$selector" | dd of="$target" bs=512 seek=1024 conv=notrunc 2>/dev/null
}
create_slot() {
    local fresh
    lock_slot
    fresh=$(mktemp "$slot_dir/.slot.XXXXXX")
    dd if=/dev/zero of="$fresh" bs=512 count=1026 2>/dev/null
    if [[ -n ${image:-} ]]; then publish "$fresh" A; else publish "$fresh" -; fi
    mv -f "$fresh" "$slot_file"
    image=$slot_file
}
swap_slot() {
    local current
    lock_slot
    [[ -f $slot_file && $(wc -c < "$slot_file") -eq 525312 ]] &&
        fuser "$slot_file" >/dev/null 2>&1 || die "No live S0 cartridge slot. Start once with --live."
    current=$(dd if="$slot_file" bs=512 skip=1024 count=1 2>/dev/null | head -c4)
    case $current in 750A|750B|750-) ;; *) die "Invalid live cartridge slot" ;; esac
    if [[ $1 == eject ]]; then publish "$slot_file" -
    elif [[ $current == 750A ]]; then publish "$slot_file" B
    else publish "$slot_file" A; fi
    # Allow two selector polls and a complete 512-sector transfer before
    # another invocation can reuse the old bank.
    sleep 3
}
# Use Main's native MGL option names. Only explicit switches override the
# defaults loaded by Main. Never edit the user's VAX750.CFG.
target_name() {
    [[ $1 =~ ^[[:alnum:]_-][[:alnum:]_.-]*\.([dD][sS][kK]|[iI][mM][gG])$ ]] ||
        die "Expected a target filename ending in .dsk or .img"
}
new_target() {
    local blocks path
    case $1 in
        RM03) blocks=131680 ;; RP04) blocks=171798 ;; RM80) blocks=242606 ;;
        RP06) blocks=340670 ;; RM05) blocks=500384 ;; RP07) blocks=1008000 ;;
        *) die "Expected RM03, RP04, RM80, RP06, RM05 or RP07" ;;
    esac
    target_name "$2"
    mkdir -p "$targets"
    path=$targets/$2
    [[ ! -e $path && ! -L $path ]] || die "Target already exists"
    # Allocate through a new descriptor with noclobber. Never truncate a pack.
    (set -C
     { dd if=/dev/zero bs=1048576 count=$((blocks/2048)) &&
       dd if=/dev/zero bs=512 count=$((blocks%2048))
     } >"$path") || die "Could not create $path"
    [[ $(wc -c <"$path") -eq $((512*blocks)) ]] || die "Short target $path"
    echo "$path"
}
target= drive0=Protect drive1=Protect
device= action= key= ram='2 MB' live=no image=
if [[ ${1:-} == start || ${1:-} == disk ]]; then
    verb=$1
    shift
    files=()
    while (( $# )); do
        case $1 in
            --live) live=yes ;;
            --device|--action|--key|--ram|--target|--db0|--db1)
                [[ $# -ge 2 ]] || die "Missing value for $1"
                case $1 in
                    --db0|--db1)
                        case $2 in
                            protect) mode=Protect ;;
                            permit) mode=Permit ;;
                            *) die "Select protect or permit" ;;
                        esac
                        if [[ $1 == --db0 ]]; then drive0=$mode; else drive1=$mode; fi ;;
                    --target) target=$(pack_dir "$2")/$2 ;;
                    --ram)
                        case $2 in
                            1|2|4|8|14) ram="$2 MB" ;;
                            128K|256K|512K) ram="${2%K} KB" ;;
                            saved) ram= ;;
                            *) die "Expected RAM in MB (1, 2, 4, 8, 14), 128K, 256K, 512K or saved" ;;
                        esac ;;
                    --device)
                        case $2 in [Aa]) device=A ;; [Bb]) device=B ;; [Cc]) device=C ;; [Dd]) device=D ;;
                            *) die "Expected boot device A, B, C or D" ;; esac ;;
                    --action)
                        case $2 in halt) action=Halt ;; boot) action=Boot ;;
                            restart-boot) action=Restart-Boot ;; restart-halt) action=Restart-Halt ;;
                            *) die "Expected halt, boot, restart-boot or restart-halt" ;; esac ;;
                    --key)
                        case $2 in local) key=Local ;; secure) key=Secure ;; remote) key=Remote ;;
                            remote-secure) key=Remote-Secure ;; off) key=Off ;;
                            *) die "Expected local, secure, remote, remote-secure or off" ;; esac ;;
                esac
                shift ;;
            -*) die "Unknown option $1" ;;
            *) files+=("$1") ;;
        esac
        shift
    done
    if (( ${#files[@]} )); then set -- "$verb" "${files[@]}"; else set -- "$verb"; fi
fi
# DB0 needs the console bootstrap tape for BOOT58 and VMB.
if [[ ${1:-} == disk ]]; then
    [[ $# == 2 ]] || die "Specify one disk from the disks list"
    set -- start CON05.TAP "$2"
fi
case ${1:-help} in
    create)
        [[ $# == 3 ]] || die "Use create MODEL filename.dsk"
        new_target "$2" "$3" ;;
    targets)
        shopt -s nullglob nocaseglob
        for item in "$targets"/*.{dsk,img}; do
            [[ -f $item ]] && printf '%s\n' "${item##*/}"
        done | sort ;;
    disks)
        [[ -d $disks ]] || die "Missing disk directory $disks"
        shopt -s nocaseglob nullglob
        for entry in "$disks"/*.{dsk,img}; do
            [[ -f $entry ]] && printf '%s\n' "${entry##*/}"
        done | sort
        ;;
    core) core ;;
    list) find "$games" -type f \( -iname '*.tap' -o -iname '*.bin' \) | sort ;;
    mount)
        [[ $# == 2 ]] || die "Specify exactly one cartridge. Use start for a new session."
        cartridge "$2"
        swap_slot mount ;;
    eject)
        [[ $# == 1 ]] || die "Eject takes no arguments"
        swap_slot eject ;;
    start)
        core
        source_dir=$disks
        if [[ $drive0 == Permit ]]; then
            [[ $# == 3 ]] || die "Select a full pack for drive 0"
            source_dir=$(pack_dir "$3")
        fi
        if [[ $drive1 == Permit && -z $target ]]; then die "Specify --target for writable drive 1"; fi
        if [[ -n $target ]]; then
            [[ ${VAX_TU58_SLOT:-S0} == S0 && -f $target && ! -L $target ]] && can_open_rw "$target" ||
                die "Missing or unwritable target $target"
            case $(wc -c < "$target" | tr -d ' ') in
                67420160|87960576|124214272|174423040|256196608|516096000) ;;
                *) die "Expected a full MASSBUS disk image" ;;
            esac
            [[ $# != 3 || ! $target -ef $source_dir/$3 ]] || die "Boot and target images must be distinct"
        fi
        if [[ $# == 1 && $1 == start && $live == no && -z $device$action$key$ram$target ]]; then
            load "$root/$rbf"
            exit
        fi
        (( $# <= 3 )) || die "Specify a cartridge and optional disk"
        if [[ $# -ge 2 ]]; then cartridge "$2"; fi
        if [[ $live == yes ]]; then
            [[ ${VAX_TU58_SLOT:-S0} == S0 ]] || die "Live media requires S0"
            create_slot
        fi
        # Main resolves the RBF from the SD root. An absolute tape path
        # avoids prepending the core games directory a second time.
        # The games directory may be backed by a read-only archive.
        launcher=$root/Scripts/VAX750-Remote.mgl
        tmp=$(mktemp "$launcher.XXXXXX")
        trap 'rm -f "$tmp"' EXIT
        # S0 keeps the F12 filename and Backspace eject in sync. Older
        # download-only builds can still be selected with VAX_TU58_SLOT=F2.
        case ${VAX_TU58_SLOT:-S0} in
            S0) kind=s; slot=0 ;;
            F2) kind=f; slot=2 ;;
            *) die "Expected VAX_TU58_SLOT=S0 or F2" ;;
        esac
        {
            printf '<mistergamedescription>\n<rbf>%s</rbf>\n' "${rbf%.*}"
            if [[ $# == 3 ]]; then printf '<option name="Drive 0" value="%s"/>\n' "$drive0"; fi
            if [[ -n $target ]]; then printf '<option name="Drive 1" value="%s"/>\n' "$drive1"; fi
            if [[ -n $ram ]]; then printf '<option name="RAM" value="%s"/>\n' "$ram"; fi
            if [[ -n $device ]]; then printf '<option name="Boot device" value="%s"/>\n' "$device"; fi
            if [[ -n $action ]]; then printf '<option name="Power-on action" value="%s"/>\n' "$action"; fi
            if [[ -n $key ]]; then printf '<option name="Key switch" value="%s"/>\n' "$key"; fi
            if [[ -n $image ]]; then
                if [[ $kind == s ]]; then image=$(mounted_path "$image"); fi
                printf '<file delay="2" type="%s" index="%s" path="%s"/>\n' "$kind" "$slot" "$image"
            fi
            if [[ $# == 3 ]]; then
                [[ $kind == s && $3 =~ ^[[:alnum:]_.-]+$ ]] || die "Expected a MASSBUS filename on a mounted-image core"
                case $3 in *.[Dd][Ss][Kk]|*.[Ii][Mm][Gg]) ;; *) die "Expected a raw .dsk or .img" ;; esac
                disk=$source_dir/$3
                [[ -f $disk ]] || die "Missing disk $disk"
                bytes=$(wc -c < "$disk" | tr -d " ")
                (( bytes > 0 && (bytes <= 174423040 || bytes == 256196608 || bytes == 516096000) && bytes % 512 == 0 )) || die "Invalid MASSBUS image size"
                if [[ $drive0 == Permit ]]; then
                    can_open_rw "$disk" || die "Cannot write pack $disk"
                    case $bytes in
                        67420160|87960576|124214272|174423040|256196608|516096000) ;;
                        *) die "Drive 0 requires a full pack for Permit" ;;
                    esac
                else
                    disk=$(mounted_path "$disk")
                fi
                printf '<file delay="1" type="s" index="1" path="%s"/>\n' "$disk"
            fi
            if [[ -n $target ]]; then
                printf '<file delay="1" type="s" index="2" path="%s"/>\n' "$target"
            fi
            printf '</mistergamedescription>\n'
        } > "$tmp"
        mv -f "$tmp" "$launcher"
        load "$launcher"
        ;;
    console)
        [[ -t 0 && -t 1 ]] || die "Use ssh -tt for the interactive console"
        [[ -c $port ]] || die "Missing FPGA UART $port"
        if fuser "$port" >/dev/null 2>&1; then die "UART is busy. Close the other session first."; fi
        echo "115200 8N1. Exit with Ctrl-A then Ctrl-X."
        exec picocom --baud 115200 --flow n --parity n --databits 8 "$port"
        ;;
    *) echo "Usage: $0 core | list | disks | disk disk.dsk | start [tape.TAP [disk.dsk]] | mount tape.TAP | eject | console"
       echo "Targets: create MODEL name.dsk | targets | disk kit.dsk --target name.dsk"
       echo "         --db0 protect|permit --db1 protect|permit (Permit requires writable full packs)"
       echo "Options: --live --device A|B|C|D --action halt|boot|restart-boot|restart-halt"
       echo "         --key local|secure|remote|remote-secure|off"
       echo "         --ram 128K|256K|512K|1|2|4|8|14|saved (default 2 MB)"
       echo "start and disk reload the VAX. With --live, mount and eject only change the TU58." ;;
esac
