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

folder=$XDG_RUNTIME_DIR/bloodshell-$WAYLAND_DISPLAY.sock.clipboard
call show false
printf 'one' | wl-copy
call history start > /dev/null
until_is "the history starts with what is there" "one" call history
printf 'two' | wl-copy
until_is "the newest goes first" "two|one" call history
printf 'one' | wl-copy
until_is "the same again is not another one" "one|two" call history
if wl-copy --help 2>&1 | grep -q -e --sensitive; then
  printf 'hunter2' | wl-copy --sensitive
  sleep 0.3
  check "a password is not kept" "one|two" "$(call history)"
else echo "skip  this wl-copy cannot say that something is a password"; fi
python3 -c 'import sys; from PIL import Image; Image.new("RGB", (40, 30), "red").save(sys.argv[1])' "$XDG_RUNTIME_DIR/red.png"
size=$(stat -c %s "$XDG_RUNTIME_DIR/red.png")
wl-copy -t image/png < "$XDG_RUNTIME_DIR/red.png"
until_is "an image" "image/png:$size|one|two" call history
check "it is in a file, and it is the same" "" "$(cmp "$(call entry 1 image)" "$XDG_RUNTIME_DIR/red.png" 2>&1)"
check "that only we can read" "700" "$(stat -c %a "$folder")"
call history_do pick 3
until_is "a text is copied again" "two" paste
until_is "and is the newest" "two|image/png:$size|one" call history
call history_do pick 2
until_is "and so is an image" "image/png" timeout 3 wl-paste -l
check "whole" "" "$(timeout 3 wl-paste -t image/png | cmp - "$XDG_RUNTIME_DIR/red.png" 2>&1)"
until_is "and is the newest too" "image/png:$size|two|one" call history
call history_do remove 1
until_is "removed" "two|one" call history
check "with its file" "" "$(ls "$folder")"
call ask
sleep 0.2
check "reading the clipboard does not bring it back" "two|one" "$(call history)"
printf 'é%.0s' $(seq 400) | wl-copy
until_is "a long text" "800" call entry 1 size
check "shows its beginning, without cutting a letter" "500" "$(call entry 1 text | tr -d '\n' | wc -c)"
call history_do pick 1
until_is "and is copied whole" "800" eval "paste | wc -c"
# 1 MB is what is read: this one would be kept cut.
head -c 1100000 /dev/zero | tr '\0' x | wl-copy
printf 'after' | wl-copy
until_is "one that is too long is not kept" "after|é*|two|one" call history
for i in $(seq 105); do printf 'n%s' "$i" | wl-copy; done
until_is "a hundred at most" "100" call entries
wl-copy -t image/png < "$XDG_RUNTIME_DIR/red.png"
until_is "another image" "image/png:$size" eval "call history | cut -d'|' -f1"
"$bs" reload; sleep 0.5
call history start > /dev/null
until_is "a reload keeps it" "image/png:$size" eval "call history | cut -d'|' -f1"
call history_do clear
until_is "cleared" "" call history
check "without files" "" "$(ls -d "$folder" 2> /dev/null)"
printf 'last' | wl-copy
until_is "and it goes on" "last" call history
wl-copy -t image/png < "$XDG_RUNTIME_DIR/red.png"
until_is "with images too" "image/png:$size|last" call history
"$bs" quit; wait "$pid"
check "closing leaves nothing" "" "$(ls -d "$folder" 2> /dev/null)"
finish
