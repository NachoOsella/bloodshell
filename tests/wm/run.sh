#!/usr/bin/env bash
# wm: in the session's Sway. With another: SWAY_BIN=/path/to/sway bench/lib/session.sh 1 bash tests/wm/run.sh
# shellcheck source=tests/lib.sh
source "$(dirname "$0")/../lib.sh"
unset XDG_CURRENT_DESKTOP
open() { foot --app-id "$1" -T "$2" sh -c "${3:-sleep 60}" > /dev/null 2>&1 & }
swaymsg -q create_output
swaymsg -q 'workspace 1; move workspace to output HEADLESS-1; focus output HEADLESS-1'
start "$root/tests/wm"
until_is "initial state" "sway 1\*v0@HEADLESS-1 2v0@HEADLESS-2 | :" call all
check "monitors" "HEADLESS-1=1* HEADLESS-2=2" "$(call monitors)"
open one "Title one"
until_is "active window" "* 1\*v1@* | one:Title one" call all
open two "Title two" 'sleep 1; printf "\033]2;Other title\007"; sleep 60'
until_is "two windows" "* 1\*v2@* | two:Title two" call all
until_is "the title changes by itself" "* | two:Other title" call all
call go 'odd "3"'
until_is "create one by its name" '* 12@* odd "3"\*v0@* | :' call all
call command "rename workspace to odd"
until_is "a command of its own" "* odd\*v0@* | :" call all
call go 1
until_is "go back" "sway 1\*v2@HEADLESS-1 2v0@HEADLESS-2 | two:*" call all
call focus 2
until_is "go by id to another monitor" "HEADLESS-1=1 HEADLESS-2=2*" call monitors
call heard > /dev/null
swaymsg -q -t send_tick 'one thing'
until_is "Sway's events, as they come" "tick:one thing" call heard
open three "Title three" 'sleep 0.3'
sleep 1
check "each one that is listened to" "*new:three*close:three*" "$(call heard)"
call query get_version; call query send_tick again; call query nothing; call order "nop"; call order "not a command"
sleep 0.3
check "questions, orders and their answers" "get_version:* tick:again send_tick:true Sway has no request called nothing nop:true not a command:false" "$(call heard)"
swaymsg -q 'mode "resize" bindsym Escape mode default'
swaymsg -q 'mode "resize"'
call keys true
until_is "the mode of the keys, from when somebody looks" "true resize" call mode
swaymsg -q 'mode "default"'
until_is "and when it changes" "true default" call mode
call keys false
swaymsg -q '[app_id="one"] urgent enable'
until_is "asks for attention" "* 1v!2@*" call all
call show false
sleep 0.2
fds=$(find "/proc/$pid/fd" -lname 'socket:*' | wc -l)
swaymsg -q workspace 7
call show true
until_is "when looking again it is up to date" "* 7\*v0@*" call all
check "turned off, it leaves no connection open" "$((fds + 1))" "$(find "/proc/$pid/fd" -lname 'socket:*' | wc -l)"
for i in $(seq 60); do swaymsg -q workspace "$((i % 9 + 1))"; done
until_is "a burst of changes" "* 7\*v0@*" call all
finish
