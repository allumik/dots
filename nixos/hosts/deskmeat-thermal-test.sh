#!/usr/bin/env bash
# Fan-curve check: idle, CPU-only, GPU-only, CPU+GPU, with cooldowns (~40 min).
# Run from a terminal inside the niri session (FurMark needs the display).
# Log: ~/thermal-<date>.log, one line every 5 s.
set -u
log=~/thermal-$(date +%F-%H%M).log
sng=$(nix build --no-link --print-out-paths nixpkgs#stress-ng)/bin/stress-ng
fm=$(NIXPKGS_ALLOW_UNFREE=1 nix build --impure --no-link --print-out-paths nixpkgs#furmark)/bin/furmark
hw() { local f; f=$(grep -lx "$1" /sys/class/hwmon/hwmon*/name | head -1); [[ -n $f ]] && dirname "$f"; }
k=$(hw k10temp); g=$(hw amdgpu); n=$(hw nct6798 || true)
[[ -n $n ]] || echo "warning: no nct6798 sensor, board fans won't be logged (rebuilt and rebooted?)"
r() { echo $(( $(cat "$1" 2>/dev/null || echo 0) / ${2:-1000} )); }
sample() {
  local fans=""
  [[ -n $n ]] && for f in "$n"/fan*_input; do fans+=" ${f##*/}=$(cat "$f")"; done
  echo "$(date +%T) $1 tctl=$(r $k/temp1_input) mhz=$(awk '/cpu MHz/{s+=$4;c++}END{printf "%d",s/c}' /proc/cpuinfo)" \
    "gpu_edge=$(r $g/temp1_input) gpu_junc=$(r $g/temp2_input) gpu_mem=$(r $g/temp3_input)" \
    "gpu_w=$(r $g/power1_average 1000000) gpu_fan=$(cat $g/fan1_input)$fans" >> "$log"
}
phase() { local name=$1 secs=$2; local end=$((SECONDS+secs)); while ((SECONDS<end)); do sample "$name"; sleep 5; done; }
cpu() { "$sng" --cpu 32 --cpu-method matrixprod --timeout "$1"s --quiet & }
gpu() { "$fm" --demo furmark-vk --width 2560 --height 1440 --fullscreen --max-time "$1" --no-score-box --disable-traces >/dev/null 2>&1 & }
phase idle 60
cpu 600; phase cpu 600; wait; phase cool 180
gpu 600; phase gpu 600; wait; phase cool 180
cpu 600; gpu 600; phase both 600; wait; phase cool 180
echo DONE >> "$log"; echo "log: $log"
