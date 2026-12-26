#!/usr/bin/env bash
# The login screen, against an imitation of greetd that speaks its protocol.
# shellcheck source=tests/lib.sh
source "$(dirname "$0")/../lib.sh"
# Several fields at once.
# shellcheck disable=SC2317  # until_is calls it
fields() { local k out=(); for k; do out+=("$(call get "$k")"); done; echo "${out[*]}"; }
export GREETD_SOCK=$XDG_RUNTIME_DIR/greetd.sock
log=$XDG_RUNTIME_DIR/greetd.log
python3 "$root/tests/greeter/fake.py" "$GREETD_SOCK" "$log" & fake=$!
trap 'kill "$fake" 2> /dev/null' EXIT
sleep 0.5
start "$root/tests/greeter"
check "available" true "$(call get available)"
call launch; call respond nothing
call login ana
until_is "asks for the password" "Password:" call get prompt
check "which is secret" true "$(call get secret)"
check "and passes on what it says" Welcome "$(call get info)"
call respond wrong
until_is "a wrong one" "Wrong user or password" call get error
until_is "goes back to the beginning" "idle false" fields stage busy
call twice bob ana
until_is "changing one's mind halfway" "ana Password:" fields user prompt
call cancel
until_is "canceling" "idle false" fields stage busy
call login ana
until_is "again" "Password:" call get prompt
call respond "pässword"
until_is "it can ask for something else" "Code: false" fields prompt secret
call respond 42
until_is "accepted" ready call get stage
check "one stage at a time" "asking idle asking idle asking ready" "$(call seen)"
call launch
until_is "it starts the session" '*"cmd": \["my-session", "--flag"\], "env": \["LANGUAGE=ñ"\], "type": "start_session"*' tail -n 1 "$log"
sleep 0.5; kill -0 "$pid" 2> /dev/null; check "and closes, which is what greetd waits for" 1 "$?"
check "nothing was sent out of turn" "0" "$(grep -c nothing "$log")"
finish
