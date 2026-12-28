#!/usr/bin/env bash
# dbus, http and service: what a config or a plugin can reach on its own.
# shellcheck source=tests/lib.sh
source "$(dirname "$0")/../lib.sh"
export no_proxy=127.0.0.1 XDG_CACHE_HOME=$XDG_RUNTIME_DIR/cache
# The session bus of the test, that nobody else is on.
dbus-daemon --session --nofork --address="unix:path=$XDG_RUNTIME_DIR/own-bus" & daemon=$!
export DBUS_SESSION_BUS_ADDRESS=unix:path=$XDG_RUNTIME_DIR/own-bus
until [[ -S $XDG_RUNTIME_DIR/own-bus ]]; do sleep 0.02; done
for py in /usr/bin/python3 /usr/bin/python3.[0-9]*[0-9]; do "$py" -c 'import dbus, gi' 2> /dev/null && break; done
mkfifo "$XDG_RUNTIME_DIR/orders"
other() { "$py" "$root/tests/open/other.py" "$XDG_RUNTIME_DIR/web" < "$XDG_RUNTIME_DIR/orders" & far=$!; exec 9> "$XDG_RUNTIME_DIR/orders"; until [[ -s $XDG_RUNTIME_DIR/web ]]; do sleep 0.02; done; }
trap 'kill "$daemon" "$far" 2> /dev/null' EXIT
other
bus() { gdbus call --session --dest test.Mine --object-path /test/Mine --method "$@" 2>&1; }

# What is noted from here on is of this order.
go() { call clear; call "$@"; }

start "$root/tests/open/config"
call base "$(cat "$XDG_RUNTIME_DIR/web")"
go ask Hello you
until_is "a call and its answer" "Hello:hi you:nil" call log
go ask Pair; until_is "with several values" 'Pair:\["a",2\]:nil' call log
go ask Quiet; until_is "or none" "Quiet:true:nil" call log
go ask Fail no; until_is "an error says why" "Fail:nil:no" call log
go typed; until_is "every type, there and back" 'typed:\["\\u0001\\u0002",{"a":true},\[7,"x"\]\]:nil' call log
go wrong; until_is "a value that does not fit is not sent" "wrong:nil:-1 does not fit in 'u'" call log
go slow; until_is "it does not wait forever" "slow:nil:*NoReply" call log
call blind; until_is "an error nobody waits for is reported" "*dbus: test.Fake Nothing:*" cat "$XDG_RUNTIME_DIR/bs.log"
go hear; sleep 0.2; echo signal >&9; until_is "a signal" "signal:a:1" call log
go deaf; sleep 0.1; echo signal >&9; sleep 0.2; check "until it stops listening" "" "$(call log)"
go look props true; until_is "properties appear in a view" "view:false:nil view:true:nil view:true:3" call log
go volume 8; until_is "and follow the changes" "*view:true:8*" call log
call clear; kill "$far"; wait "$far" 2> /dev/null; until_is "until the program leaves" "view:false:nil" call log
call clear; other; until_is "and when it comes back" "view:true:nil view:true:3" call log
call base "$(cat "$XDG_RUNTIME_DIR/web")"
call look props false

call serve; until_is "takes a name on the bus" true call owned
check "answers a call" "(5,)" "$(bus test.Mine.Add 2 3)"
check "with several values" "('a', 2)" "$(bus test.Mine.Two)"
check "says no" "*Failed: not today*" "$(bus test.Mine.Bad)"
check "an error in the function is an answer too" "*init.lua:*" "$(bus test.Mine.Broken)"
check "and what does not exist" "*UnknownMethod*" "$(bus test.Mine.Nothing)"
check "says how it is called" "*Add(in *i arg_0,*" "$(gdbus introspect --session --dest test.Mine --object-path /test/Mine | tr -s ' \n' ' ')"
check "its properties can be read" "(<'good'>,)" "$(bus org.freedesktop.DBus.Properties.Get test.Mine Mood)"
timeout 1 gdbus monitor --session --dest test.Mine > "$XDG_RUNTIME_DIR/heard" & monitor=$!
sleep 0.4; call shout; wait "$monitor"
check "sends signals" "*test.Mine.Shout ('hey', uint16 3)*PropertiesChanged ('test.Mine', {'Mood': <'better'>}, @as \[\])*" "$(cat "$XDG_RUNTIME_DIR/heard")"
call unserve; sleep 0.2; check "and gives the name back" "*ServiceUnknown*" "$(bus test.Mine.Two)"
call clear

check "a service does not run while nobody reads it" "0false" "$(call reset | sed 's/-1000/0/')"
call reset > /dev/null; call clear
go look on true; until_is "it starts when a view reads it" "start" call log
go look on false; until_is "and stops afterwards" "stop" call log
start_again() { "$bs" quit; wait "$pid"; start "$root/tests/open/config"; call base "$(cat "$XDG_RUNTIME_DIR/web")"; }
start_again
go three; until_is "its events" "start three:!" call log
check "and its values" true "$(call clock)"

go get /a; until_is "http.get" "get:true:200:/a:nil" call log
go get /redirect; until_is "follows a redirection" "get:true:200:/final:nil" call log
go get /missing; until_is "an error of the server" "get:false:404:/missing:the server answered 404" call log
go post; until_is "a post with everything" 'POST:/echo?n=1&q=a%20b%26c:{"a":"x\\"\\\\y\\n"}:s3cret:application/json:1' call log
go stream; until_is "line by line" "line:one line:two end:true" call log
go stop; sleep 0.3; check "one that stops says nothing" "" "$(call log)"
go file; sleep 0.4; call file; until_is "a file is brought once" "nil $XDG_CACHE_HOME/bloodshell/http/*.png" call log
check "only addresses of the web" "*is_not_an_address*" "$(call bad file:///etc/passwd)"
check "with nothing else inside" "*is_not_an_address*" "$(call bad $'http://a/\nurl=x')"
sed -i '/Nothing\|UnknownMethod\|Broken\|index .x./d' "$XDG_RUNTIME_DIR/bs.log"
finish
