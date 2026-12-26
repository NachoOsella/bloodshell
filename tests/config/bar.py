def bar():
    click("bar", "3"); check("click on workspace", lambda: "workspace = 3" in hyprlog())
    wheel("bar", "2", 1); check("wheel on workspaces", lambda: 'e+1' in hyprlog())
    for c, w in [("bluetooth","bluetooth"),("network","network"),("sound","sound"),("energy","energy"),("notifications","notifications"),("calendar","calendar"),("control","control"),("power","power"),("media","media")]:
        OPEN[-1] = c; click("bar", c); check(f"click opens {w}", lambda: opens(w)); click("bar", c); check(f"click closes {w}", lambda: not opens(w))
def volume():
    wheel("bar", "sound", -1); check("wheel raises volume", lambda: any(t == "50%" for t in texts("bar")))
    check("OSD appears", lambda: opens("osd")); check("OSD goes away", lambda: not opens("osd"), 4)
    click("bar", "sound", "middle"); check("middle mutes", lambda: "Muted" in " ".join(texts("bar")) or "󰝟" in " ".join(texts("bar")) or "󰖁" in " ".join(texts("bar")))
    click("bar", "sound", "middle"); click("bar", "sound", "right"); check("right opens pavucontrol", lambda: "pavucontrol" in cmds())
def track():
    click("bar", "media", "right"); check("right play/pause", lambda: "PlayPause" in fake("calls"))
    wheel("bar", "media", 1); check("wheel next", lambda: "'Next'" in fake("calls") or "Next" in fake("calls"))
def control():
    OPEN[-1] = "control"; click("bar", "control")
    click("control", "Keep awake"); check("keep awake", lambda: "󰅶" in " ".join(texts("bar")))
    click("control", "Keep awake"); check("turns off", lambda: "󰅶" not in " ".join(texts("bar")))
    click("control", "Do not disturb"); check("do not disturb", lambda: "󰂛" in " ".join(texts("bar")))
    click("control", "Do not disturb")
    check("in control", lambda: opens("control")); time.sleep(.3); click("control", "󰅂", nth=0); check("opens network", lambda: opens("network")); key("Escape"); check("Escape goes back", lambda: opens("control")); time.sleep(.25)
    click("control", "󰅂", nth=1); check("opens bluetooth", lambda: opens("bluetooth")); click("bluetooth", "󰅁"); check("back returns", lambda: opens("control"))
    click("bar", "control"); check("closes", lambda: not opens("control"))
def power():
    OPEN[-1] = "power"; click("bar", "power"); click("power", "Reboot"); check("asks for confirmation", lambda: "R again" in texts("power"))
    assert "reboot" not in cmds(); key("Escape"); check("Escape cancels", lambda: "R again" not in texts("power")); key("p"); check("P asks for confirmation", lambda: "P again" in texts("power")); key("p"); check("P twice powers off", lambda: "systemctl poweroff" in cmds()); check("closes", lambda: not opens("power"))
    click("bar", "power"); key("l"); check("L locks", lambda: "loginctl lock-session" in cmds())
def calc():
    OPEN[-1] = "center"; ipc("shell", "toggleCalculator"); time.sleep(.3); do("type 12*3"); check("calculates", lambda: "= 36" in texts("calculator"), 5)
    key("Return"); check("history", lambda: "HISTORY" in texts("calculator")); click("calculator", "+"); click("calculator", "4"); check("buttons", lambda: "= 40" in texts("calculator"), 4)
    click("calculator", "󰆏"); check("copy", lambda: sp.run(["wl-paste", "-n"], capture_output=True, text=True).stdout == "40"); click("calculator", "C"); shot("calc")
def clip():
    OPEN[-1] = "center"; ipc("shell", "toggleClipboard"); check("list", lambda: "second text" in texts("clipboard")); shot("clip")
    do("type fir"); check("filters", lambda: "first" in texts("clipboard") and "second text" not in texts("clipboard")); key("Return"); check("pastes", lambda: sp.run(["wl-paste", "-n"], capture_output=True, text=True).stdout == "first"); check("closes", lambda: not opens("clipboard"))
    ipc("shell", "toggleClipboard"); time.sleep(.4); n = len(texts("clipboard")); key("Down"); key("Delete"); check("Del deletes", lambda: len(texts("clipboard")) == n - 1)
step(bar)
step(volume)
step(track)
step(control)
step(power)
step(calc)
step(clip)
