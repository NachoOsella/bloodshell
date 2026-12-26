def bright():
    OPEN[-1] = "control"; click("bar", "control"); check("brightness 60", lambda: "60%" in texts("control"));
    ipc("shell", "showBrightnessOsd"); check("brightness OSD", lambda: opens("osd")); shot("brightness")
    move("control", "60%", dx=-150); do("click"); check("drag changes brightness", lambda: (light / "brightness").read_text().strip() != "240")
def net():
    OPEN[-1] = "network"; click("bar", "network"); check("networks", lambda: "Home 5G" in texts("network"))
def sound():
    OPEN[-1] = "sound"; click("bar", "sound"); click("sound", "WH-1000XM4"); check("changes output", lambda: "Default" in texts("sound") and texts("sound").index("Default") > texts("sound").index("WH-1000XM4"), 3)

def bt():
    OPEN[-1] = "bluetooth"; click("bar", "bluetooth"); click("bluetooth", "WH-1000XM4"); check("disconnects", lambda: "PAIRED" in texts("bluetooth") and "CONNECTED" in texts("bluetooth") and "WH-1000XM4" in texts("bluetooth") and "No devices connected." in texts("bluetooth"))
def energy():
    OPEN[-1] = "energy"; click("bar", "energy"); click("energy", "Performance"); check("profile", lambda: "performance" in fake("calls")); check("ipc power status", lambda: "manual: Performance" in ipc("power", "status")); ipc("power", "auto"); check("auto", lambda: "auto" in ipc("power", "status"))
def cal():
    OPEN[-1] = "calendar"; click("bar", "calendar"); a = texts("calendar")[0]; click("calendar", "󰅂"); check("next month", lambda: texts("calendar")[0] != a); click("calendar", "󰅁"); check("goes back", lambda: texts("calendar")[0] == a)
def system():
    OPEN[-1] = "control"; ipc("shell", "togglePopup", "system"); time.sleep(.4); check("processes", lambda: sum(bool(re.fullmatch(r"\d+\.\d%", t)) for t in texts("system")) >= 5, 5); click("system", "Memory", nth=1); time.sleep(.3); shot("system")
def media_():
    OPEN[-1] = "media"; click("bar", "media"); click("media", "󰐊"); check("play", lambda: "PlayPause" in fake("calls")); shot("media")
def notif():
    sp.run(["notify-send", "-a", "Test", "-A", "default=Open", "-A", "yes=Reply", "Hello", "Body", "-t", "1"], timeout=0.2) if 0 else sp.Popen(["notify-send", "-a", "Test", "-A", "yes=Reply", "Hello", "Body"], stdout=open(R + "/action", "w"))
    check("toast appears", lambda: "Hello" in texts("toasts")); shot("toast"); click("toasts", "Reply"); check("action arrives", lambda: open(R + "/action").read().strip() == "yes")
    sp.run(["notify-send", "-a", "Test", "Another"]); check("another", lambda: "Another" in texts("toasts")); move("toasts", "Another"); time.sleep(.5); click("toasts", "󰅖"); check("closes", lambda: "Another" not in " ".join(texts("toasts")))
    ipc("notifications", "toggleDoNotDisturb"); sp.run(["notify-send", "-a", "Test", "Quiet"]); time.sleep(.4); check("do not disturb hides it", lambda: "Quiet" not in " ".join(texts("toasts"))); OPEN[-1] = "notifications"; ipc("shell", "toggleNotificationCenter"); check("stays in the center", lambda: "Quiet" in texts("notifications")); click("notifications", "Clear all"); check("clear", lambda: "All caught up" in texts("notifications")); ipc("notifications", "toggleDoNotDisturb")
def tray_():
    fake("start_tray()"); time.sleep(.6); t = tree()["bar"]["n"]; k = [n["key"] for n in t if n["key"] and n["key"].startswith("tray:")][0]; OPEN[-1] = k
    click("bar", k); check("click activates", lambda: "Activate" in fake("calls")); click("bar", k, "right"); check("right opens menu", lambda: opens("traymenu"), 2); shot("tray")
def cap():
    ipc("shell", "toggleScreenshotMenu"); check("screenshot opens", lambda: opens("screenshot"), 3); do("move 300 300"); do("down"); do("move 500 400"); do("move 700 600"); time.sleep(.1); shot("region"); do("up"); time.sleep(.3)
    check("region", lambda: f"{W} {H} 300 300 400 300" in cmds()); check("closes", lambda: not opens("screenshot"))
    ipc("shell", "toggleScreenshotMenu"); check("opens", lambda: opens("screenshot"), 3); time.sleep(.3); key("w"); do("move 200 500"); time.sleep(.2); shot("window"); do("click"); check("window", lambda: cmds().count("--frozen") == 2)
    ipc("shell", "toggleScreenshotMenu"); check("opens", lambda: opens("screenshot"), 3); time.sleep(.15); key("Escape"); check("Escape", lambda: not opens("screenshot"))
    ipc("shell", "toggleRecording"); check("record opens", lambda: "Record" in texts("screenshot"), 3); key("s"); time.sleep(.3); shot("rec"); key("Return"); check("records", lambda: "screen-record.sh 1 0 monitor HEADLESS-1" in cmds()); check("indicator", lambda: {"󰻃", "0:01"} <= set(texts("bar")), 3); ipc("shell", "toggleRecording"); check("stops", lambda: "󰻃" not in " ".join(texts("bar")), 3)
def night():
    ipc("session", "toggleNightLight"); check("night light", lambda: "hyprsunset -t 4500" in cmds()); ipc("session", "toggleNightLight"); ipc("session", "toggleIdleInhibit"); check("keep awake", lambda: "󰅶" in " ".join(texts("bar")))
step(bright)
step(net)
step(sound)
step(bt)
step(energy)
step(cal)
step(system)
step(media_)
step(notif)
step(tray_)
step(cap)
step(night)
