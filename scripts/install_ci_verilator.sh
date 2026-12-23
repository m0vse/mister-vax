#!/usr/bin/env bash
# Match the locally validated simulator; cache the immutable Linux installation.
set -euo pipefail
repo_root=$(cd "$(dirname "$0")/.." && pwd)
install_prefix="$repo_root/build/verilator/install"
source_path="$repo_root/build/verilator/src"
sudo apt-get update
sudo apt-get install -y libfl2 zlib1g
if [[ ! -x "$install_prefix/bin/verilator" ]]; then
    sudo apt-get install -y autoconf bison flex build-essential help2man libfl-dev zlib1g-dev
    source_commit=$(python -c 'import json; print(json.load(open("fpga/mister/verilator.json"))["commit"])')
    source_tag=$(python -c 'import json; print(json.load(open("fpga/mister/verilator.json"))["tag"])')
    git clone --depth 1 --branch "$source_tag" https://github.com/verilator/verilator.git "$source_path"
    test "$(git -C "$source_path" rev-parse HEAD)" = "$source_commit"
    cd "$source_path"
    autoconf
    ./configure --prefix="$install_prefix"
    make -j2
    make install
fi
cd "$repo_root"
"$install_prefix/bin/verilator" --version
expected_version=$(python -c 'import json; print(json.load(open("fpga/mister/verilator.json"))["version"])')
"$install_prefix/bin/verilator" --version | head -1 | cut -d ' ' -f2 | \
    { read -r actual_version; test "$actual_version" = "$expected_version"; }
printf '%s\n' "$install_prefix/bin" >> "$GITHUB_PATH"
