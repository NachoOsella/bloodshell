def wifi():
    fake('__import__("builtins").setattr(__import__("builtins"), "k", [n for n in iwd.children.values() if IW + ".Network" in n.faces and n.faces[IW + ".Network"]["Name"] == "Open cafe"][0])')
    fake('k.put(IW + ".Network", "Type", "psk")'); fake('k.put(IW + ".Network", "Name", "Neighbor")')
    OPEN[-1] = "network"; click("bar", "network"); time.sleep(1.2); click("network", "Neighbor"); time.sleep(.3); shot("password"); do("type secret99"); time.sleep(.2)
    check("the password is not in inspect", lambda: "secret99" not in sp.run([B, "inspect"], capture_output=True, text=True).stdout)
    key("Return"); check("reaches iwd", lambda: "secret99" in fake("calls")); check("connected", lambda: "Neighbor" in texts("network")[:6], 4); shot("password2")
    click("network", "Disconnect"); check("disconnects", lambda: "Disconnect" not in texts("network"), 3)
    
def pics():
    from PIL import Image
    Image.new("RGB", (64, 64), "#458588").save(R + "/face.png"); Image.new("RGB", (640, 300), "#98971a").save(R + "/photo.png")
    sp.run(["notify-send", "-a", "Chat", "-h", f"string:image-path:{R}/face.png", "With photo", "avatar"]); sp.run(["notify-send", "-a", "Chat", "-h", f"string:image-path:{R}/photo.png", "With preview", "preview"]); time.sleep(.6); shot("photos")
    check("preview", lambda: tree()["toasts"]["h"] > 250); ipc("notifications", "clear"); check("clear", lambda: not texts("toasts"))
    sp.run(["wl-copy", "-t", "image/png"], stdin=open(R + "/face.png")); sp.run(["cliphist", "store"], stdin=open(R + "/photo.png")); OPEN[-1] = "center"; ipc("shell", "toggleClipboard"); time.sleep(1); shot("clipimg"); key("Return"); check("pastes image", lambda: b"PNG" in sp.run(["wl-paste"], capture_output=True).stdout[:8])
def urgent():
    ctl = open(R + "/hypr.ctl", "w"); ctl.write("raw urgent>>a5\n"); ctl.flush(); time.sleep(.4); shot("urgent"); ctl.write("workspace 4\n"); ctl.flush(); time.sleep(.4); shot("ws4")
def low():
    fake('[o.put(UP + ".Device", "Percentage", D(12.0)) for o in (display, laptop)]') ; time.sleep(.3); check("12%", lambda: "12%" in texts("bar")); shot("low")
def mic():
    q = sp.Popen(["pw-record", "/dev/null"] if 0 else ["pw-record", R + "/x.wav"]); time.sleep(1.5); check("microphone in use", lambda: "󰍬" in texts("bar"), 3); shot("mic"); click("bar", "󰍬", "right"); time.sleep(.5); check("muted", lambda: "󰍭" in texts("bar")); q.terminate(); q.wait(); click("bar", "󰍭", "right"); check("goes away", lambda: "󰍬" not in texts("bar"), 3)
def monitor2():
    sp.run(["swaymsg", "-q", "create_output"]); time.sleep(1.2); o = sp.run([B, "inspect"], capture_output=True, text=True).stdout; check("bar on both", lambda: o.count("bar@") == 2)
    ipc("shell", "togglePopup", "calendar"); time.sleep(.3); check("menu on the focused one", lambda: opens("calendar")); sp.run(["swaymsg", "-q", "output", "HEADLESS-2", "unplug"]); time.sleep(.6); check("one left", lambda: sp.run([B, "inspect"], capture_output=True, text=True).stdout.count("bar@") == 1)
def media2():
    OPEN[-1] = "media"; click("bar", "media"); time.sleep(.2); click("media", "󰒟"); check("shuffle", lambda: "Shuffle" in fake("calls")); click("media", "1:00", dx=200); check("advances", lambda: "SetPosition" in fake("calls"))
def calw():
    OPEN[-1] = "calendar"; click("bar", "calendar"); wheel("calendar", "Mo", 1); click("calendar", "No notifications"); check("goes to notifications", lambda: opens("notifications"))
def screenrec():
    OPEN[-1] = "control"; ipc("shell", "toggleRecording"); time.sleep(.6); key("Tab"); check("Tab goes to photo", lambda: "Photo" in texts("screenshot")); key("a"); check("A for all", lambda: "screenshot-all.sh \n" in cmds())
step(wifi)
step(pics)
step(urgent)
step(low)
step(mic)
step(monitor2)
step(media2)
step(calw)
step(screenrec)
