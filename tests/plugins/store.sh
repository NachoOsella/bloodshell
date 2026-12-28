#!/usr/bin/env bash
# `bloodshell add`, `update`, `remove`...: against repositories of this same computer. It needs no compositor.
#   tests/plugins/store.sh
set -u
cd "$(dirname "$0")/../.." || exit
bs=$PWD/build/bloodshell tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
export HOME=$tmp XDG_CONFIG_HOME=$tmp/config XDG_DATA_HOME=$tmp/data XDG_RUNTIME_DIR=$tmp BLOODSHELL_INDEX=$tmp/index.json
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@example.org GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@example.org
fails=0 repo=$tmp/repo lock=$tmp/config/bloodshell/plugins.lock here=$tmp/data/bloodshell/plugins
check() {
  # shellcheck disable=SC2053
  if [[ $3 == $2 ]]; then echo "ok    $1"; else echo "FAIL  $1: expected «$2», got «$3»"; fails=$((fails + 1)); fi
}
version() { # NUMBER NEEDS
  printf 'return plugin { id = "ana/weather", api = 1, version = "%s", description = "The weather", needs = { %s } }\n' "$1" "$2" > "$repo/things/weather/plugin.lua"
  git -C "$repo" add -A && git -C "$repo" commit -qm "$1"
}
mkdir -p "$repo/things/weather" "$tmp/config/bloodshell"
git init -q -b main "$repo"; version 1 'http = "a.example"'; git -C "$repo" tag v1
printf '{ "ana/weather": { "url": "file://%s", "path": "things/weather", "description": "What it is like outside" } }' "$repo" > "$tmp/index.json"

check "search" "ana/weather: What it is like outside" "$("$bs" search WEATHER)"
check "says what it asks for, and without a yes it installs nothing" "*ana/weather 1: The weather*connects to: a.example*nothing was installed" "$("$bs" add ana/weather < /dev/null 2>&1)"
check "nothing at all" "" "$(ls -A "$here")$(ls -A "$tmp/config/bloodshell")"
check "add" "*ana/weather was installed" "$(echo y | "$bs" add ana/weather)"
check "writes the version" "*\"path\": \"things/weather\", \"commit\": \"$(git -C "$repo" rev-parse HEAD)\"*" "$(cat "$lock")"
check "plugins" "ana/weather 1: The weather*connects to: a.example*file://$repo *" "$("$bs" plugins)"
check "update without anything" "ana/weather has nothing new" "$("$bs" update)"
version 2 'http = "a.example"'
check "update, if it asks for the same" "ana/weather was updated to 2" "$("$bs" update)"
version 3 'http = "a.example", exec = "sh"'
check "if it asks for more, it asks" "*runs programs: sh*stays as it was" "$("$bs" update < /dev/null)"
check "and with a yes" "*was updated to 3" "$("$bs" update ana/weather --yes)"
rm -r "$here"
check "says what is missing" "ana/weather: in plugins.lock but not here*" "$("$bs" plugins)"
version 4 ''
check "and brings it, with its version" "ana/weather was installed" "$("$bs" add)"
check "which is the one written" "ana/weather 3:*" "$("$bs" plugins)"
check "a tag" "*ana/weather 1:*was installed" "$("$bs" add ana/weather@v1 --yes)"
check "that is followed" "ana/weather has nothing new" "$("$bs" update)"
check "remove" "ana/weather was removed" "$("$bs" remove ana/weather)"
check "leaves nothing" "{} *" "$(cat "$lock") $(ls -A "$here/ana")"
check "a repository without a plugin" "*there is no plugin.lua in it" "$("$bs" add "file://$repo" --yes 2>&1)"
check "one that does not exist" "git: *" "$("$bs" add "file://$tmp/nothing" --yes 2>&1)"
check "a name that is not one" "*is not the name of a plugin*" "$("$bs" add ../x 2>&1; "$bs" add x 2>&1)"
check "a folder is linked" "*/plugins/ana/weather -> $repo/things/weather" "$(cd "$repo/things" && "$bs" add ./weather)"
check "and seen" "ana/weather 4:*from the config" "$("$bs" plugins)"
check "removing it does not touch the folder" "*was unlinked*plugin.lua" "$("$bs" remove ana/weather; ls "$repo/things/weather")"
check "no leftovers" "" "$(find "$tmp/data" -name '.new*')"
exit "$((fails > 0))"
