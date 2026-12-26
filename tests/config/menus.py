def bright():
    OPEN[-1] = "control"; click("bar", "control"); check("brillo 60", lambda: "60%" in texts("control")); 
    ipc("shell", "showBrightnessOsd"); check("OSD brillo", lambda: opens("osd")); shot("brillo")
    move("control", "60%", dx=-150); do("click"); check("arrastre cambia brillo", lambda: (luz / "brightness").read_text().strip() != "240")
def net():
    OPEN[-1] = "network"; click("bar", "network"); check("redes", lambda: "Casa 5G" in texts("network"))
def sound():
    OPEN[-1] = "sound"; click("bar", "sound"); click("sound", "WH-1000XM4"); check("cambia salida", lambda: "Default" in texts("sound") and texts("sound").index("Default") > texts("sound").index("WH-1000XM4"), 3)

def bt():
    OPEN[-1] = "bluetooth"; click("bar", "bluetooth"); click("bluetooth", "WH-1000XM4"); check("desconecta", lambda: "PAIRED" in texts("bluetooth") and "CONNECTED" in texts("bluetooth") and "WH-1000XM4" in texts("bluetooth") and "No devices connected." in texts("bluetooth"))
def energy():
    OPEN[-1] = "energy"; click("bar", "energy"); click("energy", "Performance"); check("perfil", lambda: "performance" in fake("calls")); check("ipc power status", lambda: "manual: Performance" in ipc("power", "status")); ipc("power", "auto"); check("auto", lambda: "auto" in ipc("power", "status"))
def cal():
    OPEN[-1] = "calendar"; click("bar", "calendar"); a = texts("calendar")[0]; click("calendar", "󰅂"); check("mes siguiente", lambda: texts("calendar")[0] != a); click("calendar", "󰅁"); check("vuelve", lambda: texts("calendar")[0] == a)
def system():
    OPEN[-1] = "control"; ipc("shell", "togglePopup", "system"); time.sleep(.4); check("procesos", lambda: sum(bool(re.fullmatch(r"\d+\.\d%", t)) for t in texts("system")) >= 5, 5); click("system", "Memory", nth=1); time.sleep(.3); shot("system")
def media_():
    OPEN[-1] = "media"; click("bar", "media"); click("media", "󰐊"); check("play", lambda: "PlayPause" in fake("calls")); shot("media")
def notif():
    sp.run(["notify-send", "-a", "Prueba", "-A", "default=Abrir", "-A", "si=Responder", "Hola", "Cuerpo", "-t", "1"], timeout=0.2) if 0 else sp.Popen(["notify-send", "-a", "Prueba", "-A", "si=Responder", "Hola", "Cuerpo"], stdout=open(R + "/accion", "w"))
    check("aviso", lambda: "Hola" in texts("toasts")); shot("toast"); click("toasts", "Responder"); check("acción llega", lambda: open(R + "/accion").read().strip() == "si")
    sp.run(["notify-send", "-a", "Prueba", "Otra"]); check("otro", lambda: "Otra" in texts("toasts")); move("toasts", "Otra"); time.sleep(.5); click("toasts", "󰅖"); check("cerrar", lambda: "Otra" not in " ".join(texts("toasts")))
    ipc("notifications", "toggleDoNotDisturb"); sp.run(["notify-send", "-a", "Prueba", "Callada"]); time.sleep(.4); check("no molestar no muestra", lambda: "Callada" not in " ".join(texts("toasts"))); OPEN[-1] = "notifications"; ipc("shell", "toggleNotificationCenter"); check("queda en el centro", lambda: "Callada" in texts("notifications")); click("notifications", "Clear all"); check("limpiar", lambda: "All caught up" in texts("notifications")); ipc("notifications", "toggleDoNotDisturb")
def tray_():
    fake("start_tray()"); time.sleep(.6); t = tree()["bar"]["n"]; k = [n["key"] for n in t if n["key"] and n["key"].startswith("tray:")][0]; OPEN[-1] = k
    click("bar", k); check("clic activa", lambda: "Activate" in fake("calls")); click("bar", k, "right"); check("derecho abre menú", lambda: opens("traymenu"), 2); shot("tray")
def cap():
    ipc("shell", "toggleScreenshotMenu"); check("captura abre", lambda: opens("screenshot"), 3); do("move 300 300"); do("down"); do("move 500 400"); do("move 700 600"); time.sleep(.1); shot("region"); do("up"); time.sleep(.3)
    check("región", lambda: f"{W} {H} 300 300 400 300" in cmds()); check("cierra", lambda: not opens("screenshot"))
    ipc("shell", "toggleScreenshotMenu"); check("abre", lambda: opens("screenshot"), 3); time.sleep(.3); key("w"); do("move 200 500"); time.sleep(.2); shot("window"); do("click"); check("ventana", lambda: cmds().count("--frozen") == 2)
    ipc("shell", "toggleScreenshotMenu"); check("abre", lambda: opens("screenshot"), 3); time.sleep(.15); key("Escape"); check("Escape", lambda: not opens("screenshot"))
    ipc("shell", "toggleRecording"); check("grabar abre", lambda: "Record" in texts("screenshot"), 3); key("s"); shot("rec"); key("Return"); check("graba", lambda: "screen-record.sh 1 0 monitor HEADLESS-1" in cmds()); check("indicador", lambda: "0:01" in texts("bar"), 3); ipc("shell", "toggleRecording"); check("corta", lambda: "0:0" not in " ".join(texts("bar")), 3)
def night():
    ipc("session", "toggleNightLight"); check("luz nocturna", lambda: "hyprsunset -t 4500" in cmds()); ipc("session", "toggleNightLight"); ipc("session", "toggleIdleInhibit"); check("no dormirse", lambda: "󰅶" in " ".join(texts("bar")))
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
