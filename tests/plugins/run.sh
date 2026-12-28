#!/usr/bin/env bash
# shellcheck disable=SC2016,SC2317  # the text of `eval`, and what `until_is` calls
# Plugins: their places, settings and permissions, and that one that fails takes nobody else down.
# shellcheck source=tests/lib.sh
source "$(dirname "$0")/../lib.sh"
export XDG_STATE_HOME=$XDG_RUNTIME_DIR/state XDG_DATA_HOME=$XDG_RUNTIME_DIR/data SECRET=x
cp -r "$root/tests/plugins/config" "$XDG_RUNTIME_DIR/shell"
start "$XDG_RUNTIME_DIR/shell" 1
bar() { "$bs" inspect --json | grep -o '"text":"[^"]*"' | cut -d'"' -f4 | grep -v "^bloodshell: error\|was turned off" | tr '\n' ' '; }
listed() { "$bs" ipc call plugins list | grep -- "$1" | cut -f2; }
until_is "each one in its place, with what the config chose" "size 3nil Rosario/HEADLESS-1/1 end " bar
check "badly written" "failed: bad/syntax/plugin.lua:*" "$(listed syntax)"
check "an endless loop when it starts" "failed: *" "$(listed bad/loop)"
check "an error when it is drawn" "failed: bad/draw/plugin.lua:1:*" "$(listed 'bad/draw	')"
check "an endless loop when it is drawn" "failed: *" "$(listed drawloop)"
check "from a newer version" "failed: it needs a newer bloodshell*" "$(listed old)"
check "one that does not say what it uses" "failed: bad/sneaky uses 'touch' and does not say so: needs = { exec = { \"touch\" } }" "$(listed sneaky)"
check "and it did nothing" no "$([[ -e $XDG_RUNTIME_DIR/sneaky ]] || echo no)"
check "only what it asked for" "exec:no listed:yes clipboard:no theme:no file:no dots:no own:yes http:no trick:no host:yes setting:yes dbus:no env:no proxy:no raw:no mine:yes" "$("$bs" ipc call bad/late try)"
check "its globals are its own" "nil the config can have globals too" "$(call globals)"
check "one that provides a service" "42 true" "$(call volume)"
call mix; check "and its requests" "70 true" "$(call volume)"
check "the ones that are not drawn" "chip:hi other" "$(call find hi)"
check "and if one fails" "chip:boom nil" "$(call find boom)"
until_is "it goes away" "Rosario/HEADLESS-1/1 end " bar
"$bs" ipc call ana/chip open
until_is "a menu without parent finds its button" "*menu of Rosario*" bar
check "with functions of its own, and nobody else's" "1 mine" "$("$bs" ipc call ana/chip seen)"
until_is "what it stores goes apart" '{"n":1}' cat "$XDG_STATE_HOME/bloodshell/plugins/ana/chip/seen.json"
check "a setting that does not fit" "that value does not fit" "$("$bs" ipc call plugins set ana/chip unit k)"
"$bs" ipc call plugins set ana/chip city "Mar del Plata"
until_is "a setting changes at once" "*Mar del Plata/HEADLESS-1*" bar
sed -i 's/"size "/"new "/' "$XDG_RUNTIME_DIR/shell/plugins/ana/other/plugin.lua"
until_is "a change in its file is seen on save" "new 3nil Mar del Plata/HEADLESS-1/1 *" bar
"$bs" ipc call plugins disable ana/other
until_is "one that is turned off" "Mar del Plata/HEADLESS-1/1 *" bar
check "stays in the list" off "$(listed other)"
"$bs" ipc call plugins enable ana/other
until_is "and comes back" "new 3nil *" bar
sed -i '/was turned off\|config reloaded/d' "$XDG_RUNTIME_DIR/bs.log"
finish
