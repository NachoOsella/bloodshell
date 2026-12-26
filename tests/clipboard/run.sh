#!/usr/bin/env bash
# clipboard: against wl-copy and wl-paste, in both directions, with texts that do not fit at once.
# shellcheck source=tests/lib.sh
source "$(dirname "$0")/../lib.sh"
paste() { timeout 3 wl-paste -n; }
open_fds() { find "/proc/$pid/fd" -type l | wc -l; }
printf 'from before' | wl-copy
start "$root/tests/clipboard"
until_is "reads what was already there" "from before" call get
printf 'Äpfel\nand another line' | wl-copy
until_is "notices a change" $'Äpfel\nand another line' call get
printf 'not text' | wl-copy -t image/png
until_is "an image is not text" "" call get
call copy "from Lua"
until_is "copies even when the menu closes" "from Lua" paste
until_is "and sees it as its own" "from Lua" call get
call copy "again"
until_is "copies twice in a row" "again" paste
call copy_big 900000
until_is "copies something big" "900000" eval "paste | wc -c"
until_is "reads something big" "900000" call length
(paste | head -c 10 > /dev/null) 2> /dev/null
check "a reader that leaves does no harm" "900000" "$(paste | wc -c)"
printf 'foreign' | wl-copy
until_is "stops serving its own when another copies" "foreign" call get
call show false
sleep 0.2
fds=$(open_fds)
printf 'unseen' | wl-copy
call ask
until_is "a single read" "unseen" call asked
printf 'another' | wl-copy
call ask
until_is "and another" "another" call asked
check "leaves no descriptors open" "$fds" "$(open_fds)"
wl-copy --clear
call show true
until_is "empty" "" call get
finish
