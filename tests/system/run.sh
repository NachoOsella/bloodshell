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
call detail 1
sleep 2
# The share takes two readings, which are late on a busy machine.
for _ in {1..30}; do read -r count share _ <<< "$(call get processes)"; [[ $share == "?" ]] || break; sleep 0.1; done
one=$((100 / $(nproc)))
check "processes: one takes a whole core ($count, $share%)" "1" "$((count > 5 && share > one * 7 / 10 && share <= one * 12 / 10))"
"$bs" stats | grep services
# The temperature of an NVMe drive arrives later than the rest, because reading it blocks.
if grep -qsx nvme /sys/class/hwmon/hwmon*/name; then until_is "temperature of the drive" "[1-9]*" call get drive; fi
call top
until_is "memory per program" "*:*" call get top
call detail 0
sleep 0.2
check "they turn off by themselves" "*cpu*" "$("$bs" stats | grep services)"
[[ $("$bs" stats | grep services) != *processes* ]] || check "processes stay on" "no" "yes"
kill "$busy"
finish
