#!/bin/sh
# Build a separate executable. Never install or restart MiSTer.
set -eu
here=$(CDPATH='' cd "$(dirname "$0")" && pwd)
out=${1:?supply an empty output directory}
mkdir -p "$out"
out=$(cd "$out" && pwd)
upstream=${UPSTREAM_REF:-master}
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
c++ -std=c++17 -Wall -Wextra -Werror "$here/test.cpp" -o "$work/test"
"$work/test"
git init -q "$work/src"
git -C "$work/src" fetch --depth 1 https://github.com/MiSTer-devel/Main_MiSTer.git "$upstream"
git -C "$work/src" checkout -q --detach FETCH_HEAD
python3 "$here/apply.py" "$work/src"
git -C "$work/src" add -N support/vax
git -C "$work/src" diff --check
git -C "$work/src" diff -- user_io.cpp support/vax >"$out/vax.patch"
make -C "$work/src" -j"$(nproc)"
cp "$work/src/bin/MiSTer" "$out/MiSTer-vax"
{
    echo "Main_MiSTer $(git -C "$work/src" rev-parse HEAD)"
    echo "mister-vax $(git -C "$here" rev-parse HEAD)"
    arm-none-linux-gnueabihf-gcc --version | head -1
} >"$out/versions.txt"
cp "$here/README.md" "$out/"
(cd "$out" && sha256sum MiSTer-vax versions.txt vax.patch README.md >SHA256SUMS)
