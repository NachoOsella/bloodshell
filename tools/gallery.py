#!/usr/bin/env python3
"""Draws the examples for docs/gallery.md, with `bloodshell shot`: no compositor or screen is needed.

  tools/gallery.py [NAME...]        all of them, or only those

The services are filled in with invented data. The pictures depend on the fonts of the machine, so they are made by hand
when an example changes."""
import json, pathlib, subprocess, sys

root = pathlib.Path(__file__).resolve().parent.parent


def fake(**services):
    """The Lua that fills in the services."""
    def lua(v):
        if isinstance(v, dict):
            return "{" + ", ".join(f"[{json.dumps(k)}] = {lua(x)}" for k, x in v.items()) + "}"
        return "{" + ", ".join(map(lua, v)) + "}" if isinstance(v, list) else json.dumps(v, ensure_ascii=False)
    return ["--eval", " ".join(f'fake("{name}", {lua(values)})' for name, values in services.items())]


SPACES = [{"id": i, "name": str(i), "monitor": "eDP-1", "focused": i == 2, "visible": i == 2, "urgent": False, "windows": n} for i, n in ((1, 2), (2, 1), (3, 1), (4, 0))]
DESK = dict(
    wm={"kind": "sway", "workspaces": SPACES, "window": {"title": "init.lua — bloodshell", "app": "foot"}, "monitors": [{"name": "eDP-1", "workspace": 2, "focused": True}]},
    battery={"available": True, "percent": 78, "state": "discharging", "health": 94, "rate": 7.4},
    audio={"available": True, "volume": 0.45, "mic_volume": 0.6},
    brightness={"available": True, "percent": 60},
    network={"available": True, "enabled": True, "wifi_connected": True, "ssid": "Home 5G", "strength": 0.9, "state": "connected"},
    system={"cpu": 12, "memory": {"used": 6.1e9, "total": 16e9, "ratio": 0.38}},
    media={"players": [{"id": "music", "app": "Music", "title": "Stormy night", "artist": "The Wanderers", "album": "", "status": "Playing", "length": 240, "position": 66, "position_at": 0, "rate": 0, "can_play": True, "can_next": True, "can_previous": True, "volume": 1}]},
    bluetooth={"available": True, "enabled": True, "devices": []},
)
HOURS = [14, 13, 13, 12, 12, 13, 15, 17, 19, 21, 23, 24, 25, 25, 24, 23, 22, 20, 19, 18, 17, 16, 15, 15]
WINDOWS = [{"id": i + 1, "title": t, "app": a, "active": i == 1, "monitors": ["eDP-1"], "maximized": False, "minimized": i == 2, "fullscreen": False} for i, (t, a) in
           enumerate([("Documentation", "firefox"), ("init.lua — bloodshell", "foot"), ("Music", "spotify")])]
SHOTS = {
    "integrations": ["--window", "panel", "--scale", "2", *fake(
        weather={"available": True, "temp": 21.4, "sky": "Some clouds", "hours": HOURS},
        containers={"list": [{"name": "database", "image": "postgres:17", "on": True}, {"name": "cache", "image": "valkey:8", "on": False}]},
        units={"available": True, "failed": [{"name": "backup.service", "what": "Copy of the home folder"}]})],
    "widgets": ["--window", "sheet", "--scale", "2"],
    "motion": ["--size", "560x260", "--scale", "2", "--click", "music", "--wait", "500", "--click", "Nine lamps", "--at", "0,50,100,250"],
    "drawing": ["--scale", "2", "--size", "820x560"],
    "full": ["--size", "960x340", "--scale", "2", *fake(**DESK), "--ipc", "menu toggle"],
    "minimal": ["--window", "bar", "--size", "960x200", "--scale", "2", *fake(**DESK)],
    "sway": ["--window", "bar", "--size", "960x200", "--scale", "2", *fake(**DESK, windows={"available": True, "list": WINDOWS})],
    "first": ["--size", "960x260", "--scale", "2", *fake(**DESK), "--click", "clock"],
}

out = root / "docs/gallery"
out.mkdir(exist_ok=True)
for name in sys.argv[1:] or SHOTS:
    run = subprocess.run([root / "build/bloodshell", "shot", "--background", "#11111b", *SHOTS[name], root / "examples" / name, out / f"{name}.png"], capture_output=True, text=True)
    print(f"{name}: {(run.stdout + run.stderr).strip()}")
    if run.returncode:
        sys.exit(1)
