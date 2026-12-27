#!/bin/bash
# SPDX-License-Identifier: GPL-3.0-only
# build.sh : build the eight rev_b variants in parallel with the SDK's Makefile and pack prebuilt/monogrid.vmprog
# unsigned. Run inside the syncsummoner image, see docs/hardware.md.
set -euo pipefail
export PATH=/opt/oss-cad-suite/bin:$PATH
SDK=${SDK:-/opt/upstream/videomancer-sdk} W=$(cd "$(dirname "$0")/.." && pwd)
P=$W/programs/anarkiwi/monogrid/ B=$W/build/rev_b
rm -rf "$B"; mkdir -p "$B/bitstreams" "$W/prebuilt"
variant() {
  local f=74.25; [[ $1 = sd_* ]] && f=27
  make -s -C "$SDK/fpga" VIDEOMANCER_SDK_ROOT="$SDK" PROJECT_ROOT="$P" BUILD_ROOT="$B/" PROGRAM=monogrid CONFIG="$1" \
    FREQUENCY=$f HARDWARE=rev_b CORE=yuv444_30b >"$B/$1.log" 2>&1 || { echo "$1 FAILED"; tail -5 "$B/$1.log"; return 1; }
  awk -v v="$1" -v need=$f '/Max frequency for clock/ {for (i = 1; i < NF; i++) if ($(i + 1) == "MHz") {x = $i; break}
      last = x; if (min == "" || x + 0 < min + 0) min = x}
    /ICESTORM_LC:/ {lc = $3 $4} /ICESTORM_RAM:/ {ram = $3 $4}
    END {ok = last + 0 >= need; printf "%-14s Fmax %s (lowest line %s) need %s  LC %s  RAM %s %s\n",
      v, last, min, need, lc, ram, ok ? "ok" : "TIMING FAIL"; exit !ok}' "$B/$1.log"
}
pids=(); for v in {hd,sd}_{analog,hdmi,dual,standalone}; do variant $v & pids+=($!); done
for p in "${pids[@]}"; do wait "$p"; done
(cd "$SDK/tools/toml-converter" && python3 toml_to_config_binary.py "$P/monogrid.toml" "$B/program_config.bin" --quiet)
cd "$SDK/tools/vmprog-packer"
python3 vmprog_pack.py --no-sign --hardware rev_b --toml-path "$P/monogrid.toml" "$B" "$W/prebuilt/monogrid.vmprog" >"$B/pack.log" 2>&1 ||
  { tail "$B/pack.log"; exit 1; }
ls -l "$W/prebuilt/monogrid.vmprog"
