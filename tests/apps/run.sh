#!/usr/bin/env bash
# apps: with its own data folders. List, language, install, launch and icons with inheritance.
# shellcheck source=tests/lib.sh
source "$(dirname "$0")/../lib.sh"
r=$XDG_RUNTIME_DIR
export HOME=$r/home XDG_DATA_HOME=$r/home/data XDG_DATA_DIRS=$r/system XDG_CONFIG_HOME=$r/home/config
{ export LANG=es_AR.UTF-8; } 2> /dev/null
export XDG_CURRENT_DESKTOP=Hyprland TERMINAL=$r/terminal
unset LC_ALL LC_MESSAGES
: > "$r/output"
: > "$r/terminal.txt"
sys=$XDG_DATA_DIRS/applications
mkdir -p "$sys/kde" "$XDG_DATA_HOME" "$XDG_CONFIG_HOME/gtk-3.0" "$r/a folder"
desktop() { printf '[Desktop Entry]\nType=Application\n%b' "$2" > "$1.desktop"; }
desktop "$sys/org.test.Echo" "Name=Echo\nName[es]=Zoë\nIcon=own\nStartupWMClass=WindowEcho\nPath=$r/a folder\nExec=\"$r/a program\" --name=%c %U \"50%%\"\nCategories=Utility;Test;\nActions=new;\n[Desktop Action new]\nName=New\nName[es]=Nueva\nExec=\"$r/a program\" --new\n"
desktop "$sys/kde/text" "Name=Console\nTerminal=true\nExec=top -d 3\n"
desktop "$sys/hidden" "Name=Hidden\nNoDisplay=true\nExec=true\n"
desktop "$sys/foreign" "Name=Foreign\nOnlyShowIn=GNOME;\nExec=true\n"
desktop "$sys/absent" "Name=Absent\nTryExec=no-such-thing\nExec=true\n"
desktop "$sys/broken" "Name=Broken\nExec=/no/such/path\n"
printf '#!/bin/sh\nprintf "%%s\\n" "$*" > %s/terminal.txt\n' "$r" > "$TERMINAL"; chmod +x "$TERMINAL"

printf '#!/bin/sh\npwd > %s/output\necho "$#" "$@" >> %s/output\n' "$r" "$r" > "$r/a program"; chmod +x "$r/a program"

icons=$XDG_DATA_DIRS/icons
mkdir -p "$icons"/{child/{16,64}/apps,parent/scalable/apps,hicolor/48x48/apps} "$XDG_DATA_DIRS/pixmaps"
printf '[Settings]\ngtk-icon-theme-name = child\n' > "$XDG_CONFIG_HOME/gtk-3.0/settings.ini"
printf '[Icon Theme]\nInherits=parent\nDirectories=16/apps,64/apps\n[16/apps]\nSize=16\n[64/apps]\nSize=64\n' > "$icons/child/index.theme"
printf '[Icon Theme]\nDirectories=scalable/apps\n[scalable/apps]\nSize=16\nMinSize=8\nMaxSize=512\nType=Scalable\n' > "$icons/parent/index.theme"
printf '[Icon Theme]\nDirectories=48x48/apps\n[48x48/apps]\nSize=48\nType=Threshold\n' > "$icons/hicolor/index.theme"
svg='<svg xmlns="http://www.w3.org/2000/svg" width="16" height="16"><rect width="16" height="16" fill="red"/></svg>'
for f in child/16/apps/own child/64/apps/own parent/scalable/apps/own parent/scalable/apps/inherited hicolor/48x48/apps/common; do echo "$svg" > "$icons/$f.svg"; done
echo "$svg" > "$XDG_DATA_DIRS/pixmaps/old.svg"

start "$root/tests/apps"
check "list in its language and without the hidden ones" "Broken,Console,Zoë" "$(call names)"
check "theme icon, at the most useful size" "$icons/child/64/apps/own.svg" "$(call icon own)"
check "inherited icon" "$icons/parent/scalable/apps/inherited.svg" "$(call icon inherited)"
check "hicolor icon, with extension" "$icons/hicolor/48x48/apps/common.svg" "$(call icon common.png)"
check "loose icon in pixmaps" "$XDG_DATA_DIRS/pixmaps/old.svg" "$(call icon old)"
check "icon by path" "$icons/child/16/apps/own.svg" "$(call icon "file://$icons/child/16/apps/own.svg")"
check "icon that is not found" "not found" "$(call icon nothing)"
for k in org.test.Echo windowecho Zoë echo org.test.echo.desktop; do check "find $k" "org.test.Echo" "$(call find "$k")"; done
check "find by command" "kde-text" "$(call find top)"
check "find that is not found" "not found" "$(call find nothing)"
call launch org.test.Echo
until_is "launches in its folder and with its arguments" "$r/a folder"$'\n'"2 --name=Zoë 50%" cat "$r/output"
check "categories and actions" "Utility,Test new=Nueva" "$(call about echo)"
call launch org.test.Echo new
until_is "launches an action" "$r/a folder"$'\n'"1 --new" cat "$r/output"
call launch kde-text
until_is "launches in a terminal" "-e top -d 3" cat "$r/terminal.txt"
call launch broken
until_is "says so if it could not" "broken" call failed
sleep 0.2
check "does not leave finished processes without reaping them" "" "$(pgrep -P "$pid" -r Z)"

mkdir -p "$XDG_DATA_HOME/applications"
desktop "$XDG_DATA_HOME/applications/broken" "Name=Broken\nHidden=true\n"
desktop "$XDG_DATA_HOME/applications/new" "Name=Alpha\nExec=true\nIcon=nothing\n"
echo "$svg" > "$icons/hicolor/48x48/apps/nothing.svg"
until_is "picks up what was installed and what it hid" "Alpha,Console,Zoë" call names
check "and its icons" "$icons/hicolor/48x48/apps/nothing.svg" "$(call icon nothing)"
rm "$XDG_DATA_HOME/applications/new.desktop"
until_is "and what was removed" "Console,Zoë" call names
call bench missing
finish
