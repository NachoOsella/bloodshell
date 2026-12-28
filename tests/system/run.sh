#!/usr/bin/env bash
# system: each part starts when it is read, measures for real and turns off when it is no longer read.
# shellcheck source=tests/lib.sh
source "$(dirname "$0")/../lib.sh"
cp "$(command -v bash)" "$XDG_RUNTIME_DIR/sh-busy"
"$XDG_RUNTIME_DIR/sh-busy" -c 'while :; do :; done' & busy=$!
start "$root/tests/system" 3.5
check "memory" "$(awk '/MemTotal/{print $2}' /proc/meminfo)" "$(call get memory)"
check "kernel" "$(uname -r)" "$(call get kernel)"
check "cpu with history" "[2-9] $(nproc) *" "$(call get cpu)"
check "only what is read" "services: system.cpu system.memory system.uptime system.kernel" "$("$bs" stats | grep services)"
check "processes off" "0 ? 0" "$(call get processes)"
# What the kernel gave to the busy one, in % of the machine: a whole core, if nobody else wants it.
used() { local s; s=$(< "/proc/$busy/stat"); read -r -a s <<< "${s##*) }"; echo $((s[11] + s[12])); }
call detail 1
from=$(used); began=$(date +%s%N)
sleep 2
# The share takes two readings, which are late on a busy machine.
for _ in {1..30}; do read -r count share _ <<< "$(call get processes)"; [[ $share == "?" ]] || break; sleep 0.1; done
one=$((($(used) - from) * 1000000000 * 100 / $(getconf CLK_TCK) / ($(date +%s%N) - began) / $(nproc)))
check "processes: the share of a busy one ($count, $share% of $one%)" "1" "$((count > 5 && share > one * 7 / 10 && share <= one * 12 / 10))"
"$bs" stats | grep services
# The temperature of an NVMe drive arrives later than the rest, because reading it blocks.
for f in /sys/class/hwmon/hwmon*/name; do
  [[ -r $f && $(< "$f") == nvme ]] || continue
  temp=$(cat "${f%/name}/temp1_input" 2>/dev/null || echo 0)
  if [[ $temp =~ ^[1-9][0-9]*$ ]]; then until_is "temperature of the drive" "[1-9]*" call get drive; break; fi
done
call top
until_is "memory per program" "*:*" call get top
call detail 0
sleep 0.2
check "they turn off by themselves" "*cpu*" "$("$bs" stats | grep services)"
[[ $("$bs" stats | grep services) != *processes* ]] || check "processes stay on" "no" "yes"
kill "$busy"
finish
