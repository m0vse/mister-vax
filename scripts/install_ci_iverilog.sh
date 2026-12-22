#!/usr/bin/env bash
# Linux CI only: build the immutable stable simulator used for FPGA regressions.
set -euo pipefail
repo_root=$(cd "$(dirname "$0")/.." && pwd)
install_prefix="$repo_root/build/iverilog/install"
source_path="$repo_root/build/iverilog/src"
if [[ ! -x "$install_prefix/bin/iverilog" ]]; then
    sudo apt-get update
    sudo apt-get install -y autoconf bison flex gperf build-essential
    source_commit=$(python -c 'import json; print(json.load(open("fpga/mister/iverilog.json"))["commit"])')
    git clone --depth 1 --branch v13_0 https://github.com/steveicarus/iverilog.git "$source_path"
    test "$(git -C "$source_path" rev-parse HEAD)" = "$source_commit"
    cd "$source_path"
    sh autoconf.sh
    ./configure --prefix="$install_prefix"
    make -j2
    make install
fi
"$install_prefix/bin/iverilog" -V
printf '%s\n' "$install_prefix/bin" >> "$GITHUB_PATH"
