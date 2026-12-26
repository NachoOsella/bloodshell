# Things that are hard to trigger: nearly full memory, sensors, new devices and the less common clicks.
def sh(code): sp.run(["sh", "-ec", code], check=True)
def memory():
    # Only inside the test's own namespace (bench/world/run.sh already split it off).
    assert os.environ.get("WORLD_NET") == "2"
    total = int(re.search(r"MemTotal:\s+(\d+)", open("/proc/meminfo").read())[1])
    text = re.sub(r"(MemAvailable:\s+)\d+", lambda m: m[1] + str(total * 14 // 100), open("/proc/meminfo").read())
    open(R + "/meminfo", "w").write(text); sh(f"mount --bind {R}/meminfo /proc/meminfo")
    check("memory at 86%", lambda: "86%" in texts("bar"), 11); shot("memory"); OPEN[-1] = "system"; click("bar", "system"); check("opens system", lambda: opens("system")); close()
    sh("umount /proc/meminfo"); check("memory normal", lambda: "86%" not in texts("bar"), 11)
def sensors():
    sh(f"mkdir -p {R}/class; mount -t tmpfs t {R}/class; mkdir -p {R}/class/net {R}/class/hwmon/hwmon0 {R}/class/hwmon/hwmon1; echo coretemp > {R}/class/hwmon/hwmon0/name; echo 93000 > {R}/class/hwmon/hwmon0/temp1_input; echo nvme > {R}/class/hwmon/hwmon1/name; echo 41000 > {R}/class/hwmon/hwmon1/temp1_input; mount --rbind /sys/class/net {R}/class/net; mount --move {R}/class /sys/class")
    OPEN[-1] = "control"; ipc("shell", "togglePopup", "system"); check("temperatures", lambda: any("93" in t for t in texts("system")) and any("41" in t for t in texts("system")), 4); shot("sensors")
def bluetooth_():
    fake("globals().__setitem__('new', [o for o in bluez.children.values() if o.faces.get(BZ + '.Device1', {}).get('Name') == 'Keychron K2'][0])")
    OPEN[-1] = "bluetooth"; click("bar", "bluetooth"); fake("new.put(BZ + '.Device1', 'Bonded', False)"); fake("new.put(BZ + '.Device1', 'Paired', False)"); check("nearby", lambda: "NEARBY" in texts("bluetooth"), 3)
    click("bluetooth", "Keychron K2"); check("pairs", lambda: "PAIRED" in texts("bluetooth") and "NEARBY" not in texts("bluetooth"), 4)
    click("bluetooth", "Keychron K2", "right"); check("forgets", lambda: "Keychron K2" not in texts("bluetooth"), 3); click("bluetooth", "WH-1000XM4"); check("disconnects", lambda: "No devices connected." in texts("bluetooth"), 3)
def media_():
    OPEN[-1] = "media"; click("bar", "media"); click("media", "󰑖"); check("repeats", lambda: "LoopStatus" in fake("calls")); click("media", "󰒭"); check("next", lambda: "Next" in fake("calls")); click("media", "󰒮"); check("previous", lambda: "Previous" in fake("calls"))
def tray_():
    fake("start_tray()"); time.sleep(.6); k = [n["key"] for n in tree()["bar"]["n"] if (n["key"] or "").startswith("tray:")][0]
    click("bar", k, "middle"); check("middle on the tray", lambda: "SecondaryActivate" in fake("calls")); wheel("bar", k, 1); check("wheel on the tray", lambda: "Scroll" in fake("calls"))
def clicks():
    OPEN[-1] = "notifications"; click("bar", "calendar", "right"); check("right on the clock", lambda: opens("notifications")); close()
    click("bar", "calendar", "middle"); check("middle on the clock", lambda: opens("notifications")); close()
    click("bar", "notifications", "middle"); check("middle on the bell", lambda: "󰂛" in texts("bar")); click("bar", "notifications", "middle"); check("goes back", lambda: "󰂛" not in texts("bar"))
    click("bar", "media", "middle"); check("middle on the track", lambda: "PlayPause" in fake("calls"))
def sound():
    OPEN[-1] = "sound"; click("bar", "sound");
    click("sound", "󰍬"); check("microphone off", lambda: "󰍭" in texts("sound")); check("microphone OSD", lambda: opens("osd")); click("sound", "󰍭"); check("on", lambda: "󰍭" not in texts("sound"))
    click("sound", "Microphone", dx=250); check("microphone volume", lambda: texts("sound")[texts("sound").index("Microphone") + 1] != "45%")
    q = sp.Popen(["pw-play", "--target", "0", R + "/tone.wav"]) if make_tone() else None; check("program playing", lambda: "APPLICATIONS" in texts("sound"), 4); shot("program"); q.terminate(); q.wait()
def make_tone():
    import wave
    with wave.open(R + "/tone.wav", "wb") as f: f.setnchannels(1); f.setsampwidth(2); f.setframerate(48000); f.writeframes(b"\0\0" * 48000 * 20)
    return True
def notif():
    for i in range(5): sp.run(["notify-send", "-a", "Test", f"Toast {i}"])
    time.sleep(.3); check("up to three", lambda: sum(t.startswith("Toast") for t in texts("toasts")) == 3); click("toasts", "Toast 4", "middle"); check("middle dismisses it", lambda: "Toast 4" not in texts("toasts"))
    close(); ipc("notifications", "clear"); sp.run(["notify-send", "-a", "Test", "-t", "1500", "Brief"]); check("appears", lambda: "Brief" in texts("toasts")); check("goes away by itself", lambda: "Brief" not in texts("toasts"), 8)
    OPEN[-1] = "notifications"; ipc("shell", "toggleNotificationCenter"); check("stays in the center", lambda: "Brief" in texts("notifications")); click("notifications", "󰅖"); check("dismisses the group", lambda: "Brief" not in texts("notifications"))
def control():
    OPEN[-1] = "control"; click("bar", "control"); click("control", "Wi-Fi"); check("turns off Wi-Fi", lambda: "󰤮" in texts("bar"), 3); click("control", "Wi-Fi"); time.sleep(.4); click("control", "Bluetooth"); check("turns off Bluetooth", lambda: not [n for n in tree()["bar"]["n"] if n["key"] == "bluetooth"], 3)
def leave():
    OPEN[-1] = "calendar"; click("bar", "calendar"); move("calendar", "Mo"); time.sleep(.3); do(f"move {W/2} {H-40}"); time.sleep(.35); check("still open", lambda: opens("calendar"), .05); check("closes when leaving", lambda: not opens("calendar"), 1.5)
for f in (memory, media_, tray_, clicks, sound, notif, leave, bluetooth_, control, sensors): step(f)
