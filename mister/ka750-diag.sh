#!/bin/sh
# The current CPU is the default. Never silently substitute another RBF.
set -eu
case "$#:${1:-}:${2:-}" in
    1:5:) tape=BE-S198Q-DE.TAP ;;
    1:6:) tape=BE-S199T-DE.TAP ;;
    1:7:) tape=BE-S200I-DE.TAP ;;
    1:1:) tape=BE-S029O-DE.TAP ;;
    1:2:) tape=BE-S030M-DE.TAP ;;
    *) echo "Usage: sh ka750-diag.sh 1|2|5|6|7" >&2; exit 2 ;;
esac
[ -t 0 ] && [ -t 1 ] || { echo "Use ssh -tt for diagnostics" >&2; exit 2; }
cd /media/fat/Scripts
if fuser /dev/ttyS1 >/dev/null 2>&1; then
    echo "Console busy. Exit with Ctrl-A Ctrl-X before launching." >&2
    exit 1
fi
echo "Loading current VAX750 with $tape and no disks."
case "$1" in
    1|2) echo "At >>> press Ctrl-D, then enter TE/C at RDM>." ;;
    5|6|7) echo "At >>> enter B DDA0." ;;
esac
sh ka750-ssh.sh start --device A --action halt --key local --ram 2 --speed max \
    --fp750 installed "Cartridges/diagnostics/$tape" - - -
sleep 9
exec sh ka750-ssh.sh console
