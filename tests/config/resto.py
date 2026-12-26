# Lo que cuesta provocar: memoria casi llena, sensores, equipos nuevos y los clics menos comunes.
def sh(code): sp.run(["sh", "-ec", code], check=True)
def memory():
    # Solo dentro del espacio de nombres de la prueba (bench/world/run.sh ya lo separó).
    assert os.environ.get("WORLD_NET") == "2"
    total = int(re.search(r"MemTotal:\s+(\d+)", open("/proc/meminfo").read())[1])
    text = re.sub(r"(MemAvailable:\s+)\d+", lambda m: m[1] + str(total * 14 // 100), open("/proc/meminfo").read())
    open(R + "/meminfo", "w").write(text); sh(f"mount --bind {R}/meminfo /proc/meminfo")
    check("memoria a 86 %", lambda: "86%" in texts("bar"), 11); shot("memoria"); OPEN[-1] = "system"; click("bar", "system"); check("abre sistema", lambda: opens("system")); close()
    sh("umount /proc/meminfo"); check("memoria normal", lambda: "86%" not in texts("bar"), 11)
def sensors():
    sh(f"mkdir -p {R}/clase; mount -t tmpfs t {R}/clase; mkdir -p {R}/clase/net {R}/clase/hwmon/hwmon0 {R}/clase/hwmon/hwmon1; echo coretemp > {R}/clase/hwmon/hwmon0/name; echo 93000 > {R}/clase/hwmon/hwmon0/temp1_input; echo nvme > {R}/clase/hwmon/hwmon1/name; echo 41000 > {R}/clase/hwmon/hwmon1/temp1_input; mount --rbind /sys/class/net {R}/clase/net; mount --move {R}/clase /sys/class")
    OPEN[-1] = "control"; ipc("shell", "togglePopup", "system"); check("temperaturas", lambda: any("93" in t for t in texts("system")) and any("41" in t for t in texts("system")), 4); shot("sensores")
def bluetooth_():
    fake("globals().__setitem__('nuevo', [o for o in bluez.children.values() if o.faces.get(BZ + '.Device1', {}).get('Name') == 'Keychron K2'][0])")
    OPEN[-1] = "bluetooth"; click("bar", "bluetooth"); fake("nuevo.put(BZ + '.Device1', 'Bonded', False)"); fake("nuevo.put(BZ + '.Device1', 'Paired', False)"); check("cerca", lambda: "NEARBY" in texts("bluetooth"), 3)
    click("bluetooth", "Keychron K2"); check("empareja", lambda: "PAIRED" in texts("bluetooth") and "NEARBY" not in texts("bluetooth"), 4)
    click("bluetooth", "Keychron K2", "right"); check("olvida", lambda: "Keychron K2" not in texts("bluetooth"), 3); click("bluetooth", "WH-1000XM4"); check("desconecta", lambda: "No devices connected." in texts("bluetooth"), 3)
def media_():
    OPEN[-1] = "media"; click("bar", "media"); click("media", "󰑖"); check("repetir", lambda: "LoopStatus" in fake("calls")); click("media", "󰒭"); check("siguiente", lambda: "Next" in fake("calls")); click("media", "󰒮"); check("anterior", lambda: "Previous" in fake("calls"))
def tray_():
    fake("start_tray()"); time.sleep(.6); k = [n["key"] for n in tree()["bar"]["n"] if (n["key"] or "").startswith("tray:")][0]
    click("bar", k, "middle"); check("medio en la bandeja", lambda: "SecondaryActivate" in fake("calls")); wheel("bar", k, 1); check("rueda en la bandeja", lambda: "Scroll" in fake("calls"))
def clicks():
    OPEN[-1] = "notifications"; click("bar", "calendar", "right"); check("derecho en el reloj", lambda: opens("notifications")); close()
    click("bar", "calendar", "middle"); check("medio en el reloj", lambda: opens("notifications")); close()
    click("bar", "notifications", "middle"); check("medio en la campana", lambda: "󰂛" in texts("bar")); click("bar", "notifications", "middle"); check("vuelve", lambda: "󰂛" not in texts("bar"))
    click("bar", "media", "middle"); check("medio en la pista", lambda: "PlayPause" in fake("calls"))
def sound():
    OPEN[-1] = "sound"; click("bar", "sound");
    click("sound", "󰍬"); check("micrófono apagado", lambda: "󰍭" in texts("sound")); check("OSD del micrófono", lambda: opens("osd")); click("sound", "󰍭"); check("prendido", lambda: "󰍭" not in texts("sound"))
    click("sound", "Microphone", dx=250); check("volumen del micrófono", lambda: texts("sound")[texts("sound").index("Microphone") + 1] != "45%")
    q = sp.Popen(["pw-play", "--target", "0", R + "/tono.wav"]) if make_tone() else None; check("programa sonando", lambda: "APPLICATIONS" in texts("sound"), 4); shot("programa"); q.terminate(); q.wait()
def make_tone():
    import wave
    with wave.open(R + "/tono.wav", "wb") as f: f.setnchannels(1); f.setsampwidth(2); f.setframerate(48000); f.writeframes(b"\0\0" * 48000 * 20)
    return True
def notif():
    for i in range(5): sp.run(["notify-send", "-a", "Prueba", f"Aviso {i}"])
    time.sleep(.3); check("hasta tres", lambda: sum(t.startswith("Aviso") for t in texts("toasts")) == 3); click("toasts", "Aviso 4", "middle"); check("medio lo descarta", lambda: "Aviso 4" not in texts("toasts"))
    close(); ipc("notifications", "clear"); sp.run(["notify-send", "-a", "Prueba", "-t", "1500", "Breve"]); check("aparece", lambda: "Breve" in texts("toasts")); check("se va solo", lambda: "Breve" not in texts("toasts"), 8)
    OPEN[-1] = "notifications"; ipc("shell", "toggleNotificationCenter"); check("queda en el centro", lambda: "Breve" in texts("notifications")); click("notifications", "󰅖"); check("descarta el grupo", lambda: "Breve" not in texts("notifications"))
def control():
    OPEN[-1] = "control"; click("bar", "control"); click("control", "Wi-Fi"); check("apaga el Wi-Fi", lambda: "󰤮" in texts("bar"), 3); click("control", "Wi-Fi"); time.sleep(.4); click("control", "Bluetooth"); check("apaga Bluetooth", lambda: not [n for n in tree()["bar"]["n"] if n["key"] == "bluetooth"], 3)
def leave():
    OPEN[-1] = "calendar"; click("bar", "calendar"); move("calendar", "Mo"); time.sleep(.3); do(f"move {W/2} {H-40}"); time.sleep(.35); check("todavía abierto", lambda: opens("calendar"), .05); check("cierra al irse", lambda: not opens("calendar"), 1.5)
for f in (memory, media_, tray_, clicks, sound, notif, leave, bluetooth_, control, sensors): step(f)
