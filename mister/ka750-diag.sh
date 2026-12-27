#!/bin/sh
# Start the archived RDM diagnostic core, never the VMS core.
set -eu
case "${1:-}" in
    1) tape=BE-S029O-DE.TAP ;;
    2) tape=BE-S030M-DE.TAP ;;
    *) echo "Usage: sh ka750-diag.sh 1|2" >&2; exit 2 ;;
esac
[ "$#" = 1 ] && [ -t 0 ] && [ -t 1 ] || { echo "Use ssh -tt with one tape number" >&2; exit 2; }
cd /media/fat/Scripts
if fuser /dev/ttyS1 >/dev/null 2>&1; then
    echo "Console busy. Exit with Ctrl-A Ctrl-X before launching." >&2
    exit 1
fi
export VAX_RBF=_Computer/KA750Reference_20261224_c354f9a.rbf VAX_TU58_SLOT=F2
export VAX_ROOT=/media/fat
sha256sum -c - <<CHECK
9f50e6dfc8d81191de0287bdc1923ebfe541d93a7919d931e7cc8ea22c7d3a08  /media/fat/$VAX_RBF
CHECK
test -r ka750-paste.py
bash vax750-ssh.sh start --device A --action halt --key local --ram 2 "$tape"
sleep 5
for pid in $(pidof MiSTer_Zaparoo MiSTer || true); do
    if tr '\000' '\n' <"/proc/$pid/cmdline" | grep -Fxq "/media/fat/$VAX_RBF"; then
        exec python3 -I ka750-paste.py --diag
    fi
done
echo "Diagnostic core not confirmed. No serial commands sent." >&2
exit 1
