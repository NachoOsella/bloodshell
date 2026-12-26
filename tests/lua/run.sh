#!/usr/bin/env bash
# persist, keep, reload, quit, sockets, spawn with folder and variables, image_colors and the ipc events.
# shellcheck source=tests/lib.sh
source "$(dirname "$0")/../lib.sh"
export XDG_STATE_HOME=$XDG_RUNTIME_DIR/state
saved=$XDG_STATE_HOME/bloodshell/test.json
cp -r "$root/tests/lua" "$XDG_RUNTIME_DIR/shell"
start "$XDG_RUNTIME_DIR/shell"
check "persist starts with its defaults" "1 0" "$(call loads)"
check "and writes nothing until something changes" no "$([[ -e $saved ]] || echo no)"
call count 3 > /dev/null
until_is "it stores it" '{"count":3,"list":\["a",{"b":true}\]}' cat "$saved"
call show; call count 4 > /dev/null; call reload
until_is "keep and persist go through a reload" "2 7" call loads
until_is "and an app_window that was open stays open" 1 eval "swaymsg -t get_tree | grep -c '\"Shown\"'"
check "nothing was lost on disk" '{"count":7,*' "$(cat "$saved")"

(printf 'one\ntwo\n'; sleep 0.4) | python3 -c 'import socket, sys, os
s = socket.socket(socket.AF_UNIX); s.connect(sys.argv[1]); s.sendall(sys.stdin.buffer.read()); s.shutdown(1)
out = b""
while b := s.recv(999): out += b
print(out.decode().replace("\n", "|"))' "$XDG_RUNTIME_DIR/served" > "$XDG_RUNTIME_DIR/answers"
until_is "serves a socket" "open got:one got:two close" call log
check "and answers" "you said one|you said two|" "$(cat "$XDG_RUNTIME_DIR/answers")"
call clear
python3 -c 'import socket, sys
d = socket.socket(socket.AF_UNIX); d.bind(sys.argv[1]); d.listen(1)
c = d.accept()[0]
f = c.makefile("rw")
while line := f.readline():
    if line == "bye\n": break
    f.write("echo " + line); f.flush()' "$XDG_RUNTIME_DIR/other" & other=$!
until [[ -S $XDG_RUNTIME_DIR/other ]]; do sleep 0.02; done
call connect "$XDG_RUNTIME_DIR/other"; call say again
until_is "connects to another one" "heard:echo hello heard:echo again" call log
check "and knows it is connected" true "$(call connected)"
call say bye
until_is "notices that it closed" "*again gone" call log
check "and it is known too" false "$(call connected)"; wait "$other"
call clear; call connect /nobody/here
until_is "and that nobody is there" gone call log

call clear; call run
until_is "a process with its folder and variables" "/usr good morning none" call log
python3 -c 'import sys; sys.stdout.buffer.write(b"P6\n30 20\n255\n" + (b"\xc8\0\0" * 20 + b"\0\0\xc8" * 10) * 20)' > "$XDG_RUNTIME_DIR/i.ppm"
call clear; call colors "$XDG_RUNTIME_DIR/i.ppm"
until_is "the colors of an image" "2:#c80000,#0000c8" call log
check "json.encode" '\[1,2.5,"a\\"b",{"x":false}\]' "$(call json)"
check "paths" "shell /state/bloodshell" "$(call paths)"
call file "$XDG_RUNTIME_DIR/new/folder/file"
until_is "file.write creates the folder" x cat "$XDG_RUNTIME_DIR/new/folder/file"

check "ipc list" "t clear" "$("$bs" ipc list | head -1)"
timeout 5 "$bs" ipc wait t changed > "$XDG_RUNTIME_DIR/waited" & waiter=$!
timeout 5 "$bs" ipc listen t changed > "$XDG_RUNTIME_DIR/heard" & listener=$!
sleep 0.3; call emit one two; call emit three
wait "$waiter"
check "ipc wait ends with the first event" $'one\ttwo' "$(cat "$XDG_RUNTIME_DIR/waited")"
until_is "ipc listen goes on" $'one\ttwo\nthree' cat "$XDG_RUNTIME_DIR/heard"
call count 1 > /dev/null; call count 1 > /dev/null; "$bs" quit
wait "$pid"; check "quit ends well" 0 $?
wait "$listener"; check "and ends whoever was listening" 0 $?
check "without losing what was pending" '{"count":9,*' "$(cat "$saved")"
start "$XDG_RUNTIME_DIR/shell"
check "the next one starts there, without what keep had" "1 9" "$(call loads)"
finish
