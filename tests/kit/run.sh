#!/usr/bin/env bash
# shellcheck disable=SC2016,SC2317  # the text of `eval`, and what `until_is` calls
# The kit, and the theme that comes from a color or an image.
# shellcheck source=tests/lib.sh
source "$(dirname "$0")/../lib.sh"
export HOME=$XDG_RUNTIME_DIR/home
start "$root/tests/kit/config" 1
texts() { "$bs" inspect --json | grep -o '"text":"[^"]*"' | cut -d'"' -f4 | tr '\n' ' '; }
out=$XDG_RUNTIME_DIR/x.txt
until_is "a template of its own" "#8839ef dark rgba(0, 0, 0, 0.5) hsl(0, 0%, 100%) 255" sed -n 1p "$out"
check "with all the colors" "yes end" "$(grep -q '^on_surface_variant=[0-9a-f]\{6\}$' "$out" && echo yes) $(tail -n 1 "$out")"
until_is "a command after it" yes eval '[[ -e $XDG_RUNTIME_DIR/ran ]] && echo yes'
until_is "the files of other programs" 2 eval 'grep -c "^background #\|^active_tab_background #" "$HOME/.config/kitty/bloodshell.conf"'
until_is "for both GTK" 2 eval 'cat "$HOME"/.config/gtk-?.0/bloodshell.css | grep -c "accent_bg_color #"'
for seed in "#8839ef" "#ffff00" "#0000ff" "#ff0000" "#808080" "#00ff40" "#102000"; do
  call seed "$seed"
  for dark in true false; do call dark $dark; check "what is read can be read: $seed, dark $dark" ok "$(call contrast)"; done
done
until_is "light, in the file too" "#102000 light *" sed -n 1p "$out"
rm "$XDG_RUNTIME_DIR/ran"; call dark false; sleep 0.3
check "what does not change is not written again" no "$([[ -e $XDG_RUNTIME_DIR/ran ]] || echo no)"
printf 'P6\n8 8\n255\n' > "$XDG_RUNTIME_DIR/w.ppm"; for i in $(seq 64); do if ((i < 40)); then printf '\x20\x20\x24'; else printf '\xe0\x40\x20'; fi; done >> "$XDG_RUNTIME_DIR/w.ppm"
if command -v python3 > /dev/null && python3 -c 'import PIL' 2> /dev/null; then
  python3 -c 'import sys; from PIL import Image; Image.open(sys.argv[1]).save(sys.argv[2])' "$XDG_RUNTIME_DIR/w.ppm" "$XDG_RUNTIME_DIR/w.png"
  call image "$XDG_RUNTIME_DIR/w.png"
  until_is "from an image, the most vivid" "#e?????*" sed -n 1p "$out"
fi
if [[ ! -x $root/build/bench/input ]]; then echo "the keys are not tried: bench/lib/build.sh is missing"; finish; fi
coproc IN { "$root/build/bench/input"; }
input() { echo "$*" >&"${IN[1]}"; read -r _ <&"${IN[0]}"; }
key() { for k in "$@"; do input key "$k"; done; }
input size 1920 1200; key a
call set menu true
until_is "a menu" "*Title Off First Second*" texts
key Down; key Down; key Down; key Return
until_is "the keys go over what cannot be chosen, and around" "first" call log
until_is "and it closes" "More Hover end " texts
call set menu true; sleep 0.3; key Up; key Return; sleep 0.2
check "one that stays" "second" "$(call log)"
key Escape
until_is "Escape closes it" "More Hover end " texts
input move 90 16; sleep 0.1; input move 92 16
until_is "some words when the pointer stays" "*some words *" texts
input move 900 700
until_is "and not when it leaves" "More Hover end " texts
call set asking true
until_is "a dialog" "*Delete it? It cannot be undone Cancel Delete *" texts
sleep 0.3
key Return
until_is "Enter is the last action" "closed deleted" call log
call set form true
until_is "a form" "*Notes one Box Tile on Setting a B *" texts
sleep 0.3
input type " two"; key Return; input type "three four five six seven eight nine ten eleven twelve"
until_is "several lines" $'one two\nthree four five six seven eight nine ten eleven twelve' call notes
key Up; key Up; key Home; input type "0"; key End; input type "9"
until_is "the arrows, Home and End" $'0one two9\nthree*' call notes
key ctrl+Return
until_is "ctrl+Enter sends it" "sent" call log
finish
