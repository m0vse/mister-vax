#!/bin/sh
# MiSTer host-only peer for the VAX DEUNA. No LAN interface or forwarding.
set -eu
ns=ka750-ucx
tap=vax750
helper=$(dirname "$0")/ka750-tap
peer() { ip netns exec "$ns" "$@"; }
case "${1:-}" in
    status)
        peer ip -o -4 addr show dev "$tap"
        peer ip -s link show dev "$tap"
        peer ip neigh show dev "$tap"
        ;;
    ping) peer ping -4 -c 3 -W 2 192.0.2.2 ;;
    run)
        # Refuse existing namespaces, including another live copy.
        test -x "$helper"
        ip netns add "$ns"
        pid=
        cleanup() {
            if [ -n "$pid" ]; then
                kill "$pid" 2>/dev/null || :
                wait "$pid" 2>/dev/null || :
            fi
            ip netns del "$ns"
        }
        trap cleanup EXIT
        trap 'exit 0' HUP INT TERM
        peer ip link set lo up
        ip netns exec "$ns" "$helper" &
        pid=$!
        tries=0
        until peer ip link show dev "$tap" >/dev/null 2>&1; do
            kill -0 "$pid" 2>/dev/null || exit 1
            tries=$((tries+1))
            [ "$tries" -lt 50 ] || exit 1
            sleep 0.1
        done
        peer ip addr add 192.0.2.1/24 dev "$tap"
        peer ip link set dev "$tap" up
        echo "Isolated UCX peer ready at 192.0.2.1/24. Use 192.0.2.2 for VMS."
        wait "$pid"
        pid=
        ;;
    *) echo "Usage: sh $0 run|status|ping" >&2; exit 2 ;;
esac
