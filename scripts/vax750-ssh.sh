#!/bin/bash
# MiSTer Linux. Call over ssh -tt for an interactive console.
set -eu
root=${VAX_ROOT:-/media/fat}
fifo=${VAX_FIFO:-/dev/MiSTer_cmd}
port=${VAX_PORT:-/dev/ttyS1}
rbf=${VAX_RBF:-}
games=$root/games/VAX750/Cartridges
disks=$root/games/VAX750/Disks
die() { echo "$*" >&2; exit 1; }
# Main can open CIFS images O_RDWR even when the server denies writes.
# Both S slots are read-only in this core. Cache an immutable snapshot
# locally so menu and CLI loads do not depend on remote write access.
mounted_path() {
    local source=$1 mode=${VAX_MEDIA_CACHE:-auto} fs sum dir target tmp
    case $mode in
        auto)
            fs=$(stat -f -c %T "$source" 2>/dev/null || true)
            case $fs in smb*|cifs*) ;; *) printf '%s\n' "$source"; return ;; esac ;;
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
# Use Main's native MGL option names. Only explicit switches override the
# defaults loaded by Main. Never edit the user's VAX750.CFG.
device= action= key=
if [[ ${1:-} == start || ${1:-} == disk || ${1:-} == mount ]]; then
    verb=$1
    shift
    files=()
    while (( $# )); do
        case $1 in
            --device|--action|--key)
                [[ $# -ge 2 ]] || die "Missing value for $1"
                case $1 in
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
    disks)
        [[ -d $disks ]] || die "Missing disk directory $disks"
        shopt -s nocaseglob nullglob
        for entry in "$disks"/*.{dsk,img}; do
            [[ -f $entry ]] && printf '%s\n' "${entry##*/}"
        done | sort
        ;;
    core) core ;;
    list) find "$games" -type f \( -iname '*.tap' -o -iname '*.bin' \) | sort ;;
    start|mount)
        core
        if [[ $# == 1 && $1 == start && -z $device$action$key ]]; then
            load "$root/$rbf"
            exit
        fi
        if [[ $# != 1 || $1 != start ]]; then
            [[ ( $# == 2 || $# == 3 ) && $2 =~ ^[[:alnum:]_.-]+$ ]] || die "Specify a cartridge and optional RP06 image filename"
            name=$2
            case $name in *.[Tt][Aa][Pp]|*.[Bb][Ii][Nn]) ;; *) die "Expected a TU58 .tap or .bin" ;; esac
            matches=()
            for d in "$games" "$games/console" "$games/diagnostics"; do
                if [[ -f $d/$name ]]; then matches+=("$d/$name"); fi
            done
            [[ ${#matches[@]} == 1 ]] || die "Cartridge missing or ambiguous: $name"
            image=${matches[0]}
            [[ $(wc -c < "$image") -eq 262144 ]] || die "Expected a 256 KiB TU58 cartridge"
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
            if [[ -n $device ]]; then printf '<option name="Boot device" value="%s"/>\n' "$device"; fi
            if [[ -n $action ]]; then printf '<option name="Power-on action" value="%s"/>\n' "$action"; fi
            if [[ -n $key ]]; then printf '<option name="Key switch" value="%s"/>\n' "$key"; fi
            if [[ $# -ge 2 ]]; then
                if [[ $kind == s ]]; then image=$(mounted_path "$image"); fi
                printf '<file delay="2" type="%s" index="%s" path="%s"/>\n' "$kind" "$slot" "$image"
            fi
            if [[ $# == 3 ]]; then
                [[ $kind == s && $3 =~ ^[[:alnum:]_.-]+$ ]] || die "Expected an RP06 filename on a mounted-image core"
                case $3 in *.[Dd][Ss][Kk]|*.[Ii][Mm][Gg]) ;; *) die "Expected a raw .dsk or .img" ;; esac
                disk=$disks/$3
                [[ -f $disk ]] || die "Missing disk $disk"
                bytes=$(wc -c < "$disk")
                (( bytes > 0 && bytes <= 174423040 && bytes % 512 == 0 )) || die "Invalid RP06 image size"
                disk=$(mounted_path "$disk")
                printf '<file delay="1" type="s" index="1" path="%s"/>\n' "$disk"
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
    *) echo "Usage: $0 core | list | disks | disk disk.dsk | start [tape.TAP [disk.dsk]] | mount tape.TAP [disk.dsk] | console"
       echo "Options: --device A|B|C|D --action halt|boot|restart-boot|restart-halt"
       echo "         --key local|secure|remote|remote-secure|off"
       echo "Starting or mounting reloads the core and resets the VAX." ;;
esac
