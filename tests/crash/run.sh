#!/usr/bin/env bash
# If it crashes it opens again by itself, but not if it had just started.
# shellcheck source=tests/lib.sh
source "$(dirname "$0")/../lib.sh"
r=$XDG_RUNTIME_DIR
export XDG_DATA_HOME=$r/data XDG_DATA_DIRS=$r/data
mkdir -p "$r/data/applications" "$r/a config"
cp "$root/tests/crash/init.lua" "$r/a config/"
printf '[Desktop Entry]\nType=Application\nName=Test\nExec=sleep 1234\n' > "$r/data/applications/test.desktop"
# shellcheck disable=SC2317  # until_is calls them
{
  ready() { call ready 2> /dev/null; }
  bars() { "$bs" inspect 2> /dev/null | grep -c '^bar@'; }
  # The report and the new process write at the same time.
  both() { grep -q "SIG$1" "$r/bs.log" && grep -q backtrace "$r/bs.log" && grep -c "open again" "$r/bs.log"; }
  log() { tr '\n' ' ' < "$r/bs.log"; }
  children() { pgrep -P "$pid" -l | cut -d' ' -f2 | tr '\n' ' '; }
  alive() { kill -0 "$1" 2> /dev/null && echo yes || echo no; }
}
young() { start "$root/tests/crash"; kill -SEGV "$pid"; wait "$pid"; echo "$?"; }
check "one that has just started is not opened again" 139 "$(young 2> /dev/null)"
check "and it says why it ended" "*SIGSEGV*backtrace*" "$(log)"
# Blood leaves this way when an index is out of range, and nothing in the binary does it on purpose.
printf '%s\n' '#include <signal.h>' '#include <unistd.h>' 'static void out(int s) { write(2, "SIGUSR1 backtrace\n", 18); _exit(101); }' \
  '__attribute__((constructor)) static void on(void) { signal(SIGUSR1, out); }' > "$r/out.c"
cc -shared -fPIC -w -o "$r/out.so" "$r/out.c"
LD_PRELOAD=$r/out.so start "$r/a config"
call launch
until_is "a program is open" "sleep " children
sleep 10
for s in SEGV USR1; do
  [[ $s == USR1 ]] && sleep 10.5
  : > "$r/bs.log"
  kill "-$s" "$pid"
  sleep 0.05
  until_is "comes back after SIG$s" yes ready
  until_is "with its bar" 1 bars
  until_is "in the log, the report and that it came back" 1 both "$s"
  check "the same process" yes "$(alive "$pid")"
  until_is "the program is still open and nothing else is left" "sleep " children
done
call launch
until_is "opens another one" "sleep sleep " children
check "that does not hear about the crash" 0 "$(tr '\0' '\n' < "/proc/$(pgrep -n -P "$pid")/environ" | grep -c CRASHED)"
pkill -P "$pid"
until_is "and when the program ends, it is reaped" "" children
: > "$r/bs.log"
finish
