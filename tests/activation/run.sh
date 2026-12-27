#!/usr/bin/env bash
# What is opened or answered with a click takes along the permission to have the focus.
# shellcheck source=tests/lib.sh
source "$(dirname "$0")/../lib.sh"
# shellcheck disable=SC2317  # until_is calls it
said() { cat "$1" 2> /dev/null; }
if [[ ! -x $root/build/bench/input ]]; then echo "ok    skipped: bench/lib/build.sh builds what clicks"; exit 0; fi
r=$XDG_RUNTIME_DIR
export XDG_DATA_HOME=$r/data XDG_DATA_DIRS=$r/data
mkdir -p "$r/data/applications"
printf '[Desktop Entry]\nType=Application\nName=Test\nExec=%s\n' "$r/program" > "$r/data/applications/test.desktop"
# It takes a while to start, as programs do.
# shellcheck disable=SC2016  # the program expands it
printf '#!/bin/sh\necho "token:$XDG_ACTIVATION_TOKEN" > %s/output\nsleep 1\nexec foot --app-id late sleep 20 2> /dev/null\n' "$r" > "$r/program"
chmod +x "$r/program"
: > "$r/item"
start "$root/tests/activation"
for py in /usr/bin/python3 /usr/bin/python3.[0-9]*[0-9]; do "$py" -c "import dbus, gi" 2> /dev/null && break; done
"$py" "$root/tests/activation/item.py" "$r/item" & item=$!
gdbus monitor --session --dest org.freedesktop.Notifications > "$r/signals" 2>&1 & monitor=$!
trap 'kill $item $monitor' EXIT
gdbus call --session --dest org.freedesktop.Notifications --object-path /org/freedesktop/Notifications --method org.freedesktop.Notifications.Notify app 0 "" Title "" "['open', 'Open']" "{}" 0 > /dev/null
until_is "a notification and an icon" "1 1" call ready
call launch
until_is "without a click there is no permission" "token:" said "$r/output"
sleep 1.3
coproc IN { "$root/build/bench/input"; }
input() { echo "$*" >&"${IN[1]}"; read -r _ <&"${IN[0]}"; }
input size 1920 1200; sleep 0.6
swaymsg -q '[app_id=late] kill'; swaymsg -q workspace 3; rm "$r/output"
input move 50 20; input click left
until_is "with a click there is" "token:?*" said "$r/output"
swaymsg -q workspace 5
# shellcheck disable=SC2317  # until_is calls it
where() { swaymsg -t get_tree | python3 -c 'import json, sys
def walk(n, space):
    space = n["name"] if n["type"] == "workspace" else space
    if n.get("app_id") == "late": print(space)
    for c in n["nodes"] + n["floating_nodes"]: walk(c, space)
walk(json.load(sys.stdin), "")'; }
until_is "and Sway accepts it: it opens where the click was" 3 where
input move 150 20; input click left
until_is "an answered notification" "ActivationToken (uint32 1, '?*')*ActionInvoked (uint32 1, 'open')*" eval "grep -o 'Notifications.A.*' '$r/signals' | cut -d. -f2 | tr '\n' ' '"
input move 250 20; input click left
until_is "and the icon" "token activate " eval "tr '\n' ' ' < '$r/item'"
finish
