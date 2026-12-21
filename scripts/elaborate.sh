#!/usr/bin/env bash
# Compile board hierarchies independently: there is no complete system top yet.
set -u
cd "$(dirname "$0")/../comet-rtl"
mkdir -p ../reports
mapfile -t sources < <(find src -name '*.v' -type f | sort)
result=0
for top in ka750_dpm ka750_mic ccs; do
  if iverilog -g2012 -I inc -s "$top" -o "../reports/$top.vvp" "${sources[@]}" > "../reports/$top.log" 2>&1; then
    echo "$top: elaboration passed (not a simulation)"
  else
    echo "$top: elaboration failed"
    cat "../reports/$top.log"
    result=1
  fi
done
exit "$result"
