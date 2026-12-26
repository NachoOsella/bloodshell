#!/usr/bin/env python3
"""A fake Hyprland: it answers on its two sockets with a fixed desktop and reports the changes.

It lets both bars see the same thing inside Sway. It is driven by writing lines to
$XDG_RUNTIME_DIR/hypr.ctl, for example `workspace 3` or `raw urgent>>a1`.
"""
import asyncio
import json
import os
import subprocess

run = os.environ["XDG_RUNTIME_DIR"]
folder = f"{run}/hypr/{os.environ['HYPRLAND_INSTANCE_SIGNATURE']}"
os.makedirs(folder, exist_ok=True)


def real_outputs():
    """The real compositor's monitors, with Sway's names."""
    if sig := os.environ.get("BENCH_HYPR"):
        found = json.loads(subprocess.check_output(["hyprctl", "-i", sig, "-j", "monitors"]))
        return [{"name": m["name"], "scale": m["scale"], "current_mode": m, "rect": m} for m in found]
    return json.loads(subprocess.check_output(["swaymsg", "-t", "get_outputs", "-r"]))


outputs = real_outputs()
listeners, log = [], open(f"{run}/hypr.log", "a", buffering=1)
active = 2
clients = [
    # address, class, title, workspace, x, y, width, height, floating
    ("a1", "foot", "nvim — bloodshell", 1, 5, 35, 760, 900, False),
    ("a2", "zen", "Documentation — Zen Browser", 2, 5, 35, 900, 900, False),
    ("a3", "foot", "~/dev", 2, 910, 35, 620, 900, False),
    ("a4", "org.gnome.Nautilus", "Downloads", 2, 400, 200, 700, 480, True),
    ("a5", "discord", "Discord", 4, 5, 35, 1500, 900, False),
]


def ws(i):
    return {"id": i, "name": str(i)}


def monitors():
    out = []
    for i, o in enumerate(outputs):
        mode, scale = o["current_mode"], o["scale"]
        out.append({
            "id": i, "name": o["name"], "description": "Screen", "make": "", "model": "", "serial": "", "width": mode["width"], "height": mode["height"],
            "refreshRate": 60.0, "x": o["rect"]["x"], "y": o["rect"]["y"], "activeWorkspace": ws(active if i == 0 else 6), "specialWorkspace": {"id": 0, "name": ""},
            "reserved": [0, 30, 0, 0], "scale": scale, "transform": 0, "focused": i == 0, "dpmsStatus": True, "vrr": False, "disabled": False, "availableModes": []})
    return out


def client(c):
    a, kind, title, w, x, y, wd, h, floating = c
    order = 0 if w == active else 1
    return {"address": "0x" + a, "mapped": True, "hidden": False, "at": [x, y], "size": [wd, h], "workspace": ws(w), "floating": floating, "pseudo": False, "monitor": 0,
            "class": kind, "title": title, "initialClass": kind, "initialTitle": title, "pid": 1000, "xwayland": False, "pinned": False, "fullscreen": 0,
            "fullscreenClient": 0, "grouped": [], "tags": [], "swallowing": "0x0", "focusHistoryID": order, "inhibitingIdle": False}


def workspaces():
    used = sorted({c[3] for c in clients} | {active})
    return [{**ws(w), "monitor": outputs[0]["name"], "monitorID": 0, "windows": sum(c[3] == w for c in clients), "hasfullscreen": False,
             "lastwindow": "0x0", "lastwindowtitle": "", "ispersistent": False} for w in used]


def answer(q):
    flags, _, name = q.partition("/")
    if not name:
        flags, name = "", q
    word = name.split(" ")[0]
    here = [c for c in clients if c[3] == active]
    if word == "monitors":
        return json.dumps(monitors())
    if word == "workspaces":
        return json.dumps(workspaces())
    if word == "clients":
        return json.dumps([client(c) for c in clients])
    if word == "activewindow":
        return json.dumps(client(here[0]) if here else {})
    if word == "activeworkspace":
        return json.dumps(next(w for w in workspaces() if w["id"] == active))
    if word == "status":
        # The versions without a config in Lua do not know the question.
        return "unknown request" if os.environ.get("HYPR_CLASSIC") else json.dumps({"configProvider": "lua"})
    log.write(q + "\n")
    return "ok"


async def request(reader, writer):
    q = (await reader.read(65536)).decode()
    if q.startswith("[[BATCH]]"):
        text = "\n\n\n".join(answer(x.strip()) for x in q[9:].split(";") if x.strip())
    else:
        text = answer(q)
    writer.write(text.encode())
    try:
        await writer.drain()
    except ConnectionError:
        pass
    writer.close()


async def events(reader, writer):
    listeners.append(writer)
    await reader.read()  # returns when the other side closes
    listeners.remove(writer)


def emit(line):
    for w in list(listeners):
        w.write((line + "\n").encode())


def control(line):
    global active, outputs
    word, _, rest = line.partition(" ")
    if word == "workspace":
        active = int(rest)
        emit(f"workspace>>{active}")
        emit(f"workspacev2>>{active},{active}")
        emit(f"focusedmon>>{outputs[0]['name']},{active}")
    elif word == "outputs":
        outputs = real_outputs()
        emit(f"monitoraddedv2>>{len(outputs) - 1},{outputs[-1]['name']},x")
    elif word == "raw":
        emit(rest)


async def main():
    await asyncio.start_unix_server(request, f"{folder}/.socket.sock")
    await asyncio.start_unix_server(events, f"{folder}/.socket2.sock")
    os.mkfifo(f"{run}/hypr.ctl")
    fd = os.open(f"{run}/hypr.ctl", os.O_RDWR | os.O_NONBLOCK)
    buf = b""

    def ready():
        nonlocal buf
        buf += os.read(fd, 4096)
        while b"\n" in buf:
            line, buf = buf.split(b"\n", 1)
            control(line.decode())

    asyncio.get_running_loop().add_reader(fd, ready)
    open(f"{run}/hypr.ready", "w").close()
    await asyncio.Event().wait()


asyncio.run(main())
