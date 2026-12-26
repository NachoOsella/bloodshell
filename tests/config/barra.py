def bar():
    click("bar", "3"); check("clic en escritorio", lambda: "workspace = 3" in hyprlog())
    wheel("bar", "2", 1); check("rueda en escritorios", lambda: 'e+1' in hyprlog())
    for c, w in [("bluetooth","bluetooth"),("network","network"),("sound","sound"),("energy","energy"),("notifications","notifications"),("calendar","calendar"),("control","control"),("power","power"),("media","media")]:
        OPEN[-1] = c; click("bar", c); check(f"clic abre {w}", lambda: opens(w)); click("bar", c); check(f"clic cierra {w}", lambda: not opens(w))
def volume():
    wheel("bar", "sound", -1); check("rueda sube volumen", lambda: any(t == "50%" for t in texts("bar")))
    check("aparece OSD", lambda: opens("osd")); check("OSD se va", lambda: not opens("osd"), 4)
    click("bar", "sound", "middle"); check("medio silencia", lambda: "Muted" in " ".join(texts("bar")) or "󰝟" in " ".join(texts("bar")) or "󰖁" in " ".join(texts("bar")))
    click("bar", "sound", "middle"); click("bar", "sound", "right"); check("derecho abre pavucontrol", lambda: "pavucontrol" in cmds())
def track():
    click("bar", "media", "right"); check("derecho play/pause", lambda: "PlayPause" in fake("calls"))
    wheel("bar", "media", 1); check("rueda siguiente", lambda: "'Next'" in fake("calls") or "Next" in fake("calls"))
def control():
    OPEN[-1] = "control"; click("bar", "control")
    click("control", "Keep awake"); check("no dormirse", lambda: "󰅶" in " ".join(texts("bar")))
    click("control", "Keep awake"); check("se apaga", lambda: "󰅶" not in " ".join(texts("bar")))
    click("control", "Do not disturb"); check("no molestar", lambda: "󰂛" in " ".join(texts("bar")))
    click("control", "Do not disturb")
    check("en control", lambda: opens("control")); time.sleep(.3); click("control", "󰅂", nth=0); check("entra a red", lambda: opens("network")); key("Escape"); check("Escape vuelve", lambda: opens("control")); time.sleep(.25)
    click("control", "󰅂", nth=1); check("entra a bluetooth", lambda: opens("bluetooth")); click("bluetooth", "󰅁"); check("Volver vuelve", lambda: opens("control"))
    click("bar", "control"); check("cierra", lambda: not opens("control"))
def power():
    OPEN[-1] = "power"; click("bar", "power"); click("power", "Reboot"); check("pide confirmar", lambda: "R again" in texts("power"))
    assert "reboot" not in cmds(); key("Escape"); check("Escape cancela", lambda: "R again" not in texts("power")); key("p"); check("P pide confirmar", lambda: "P again" in texts("power")); key("p"); check("P dos veces apaga", lambda: "systemctl poweroff" in cmds()); check("cierra", lambda: not opens("power"))
    click("bar", "power"); key("l"); check("L bloquea", lambda: "loginctl lock-session" in cmds())
def calc():
    OPEN[-1] = "center"; ipc("shell", "toggleCalculator"); time.sleep(.3); do("type 12*3"); check("calcula", lambda: "= 36" in texts("calculator"), 5)
    key("Return"); check("historial", lambda: "HISTORY" in texts("calculator")); click("calculator", "+"); click("calculator", "4"); check("botones", lambda: "= 40" in texts("calculator"), 4)
    click("calculator", "󰆏"); check("copia", lambda: sp.run(["wl-paste", "-n"], capture_output=True, text=True).stdout == "40"); click("calculator", "C"); shot("calc")
def clip():
    OPEN[-1] = "center"; ipc("shell", "toggleClipboard"); check("lista", lambda: "segundo texto" in texts("clipboard")); shot("clip")
    do("type prim"); check("filtra", lambda: "primero" in texts("clipboard") and "segundo texto" not in texts("clipboard")); key("Return"); check("pega", lambda: sp.run(["wl-paste", "-n"], capture_output=True, text=True).stdout == "primero"); check("cierra", lambda: not opens("clipboard"))
    ipc("shell", "toggleClipboard"); time.sleep(.4); n = len(texts("clipboard")); key("Down"); key("Delete"); check("Del borra", lambda: len(texts("clipboard")) == n - 1)
step(bar)
step(volume)
step(track)
step(control)
step(power)
step(calc)
step(clip)
