#!/bin/sh
# Run on MiSTer with a verified build date and SHA-256. Read the RBF on stdin.
set -eu
day=${1-}
digest=${2-}
case "$day" in
    [0-9][0-9][0-9][0-9][0-9][0-9][0-9][0-9]) ;;
    *) echo "Expected YYYYMMDD" >&2; exit 2 ;;
esac
case "$digest" in
    *[!a-f0-9]*) exit 2 ;;
esac
[ "${#digest}" -eq 64 ] || exit 2
cd "${MISTER_ROOT:-/media/fat}/_Computer"
target="VAX750_$day.rbf"
tmp=$(mktemp .ka750.XXXXXX)
trap 'rm -f "$tmp"' EXIT
trap 'exit 1' HUP INT TERM
cat >"$tmp"
test -s "$tmp"
printf '%s  %s\n' "$digest" "$tmp" | sha256sum -c -
mv -f "$tmp" "$target"
sha256sum "$target"
