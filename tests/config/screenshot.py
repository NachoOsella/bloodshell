# La captura verdadera, con el script de los dotfiles.
import shutil
from PIL import Image
shutil.copy(os.environ["DOTS"] + "/hypr/.config/hypr/scripts/screenshot-all.sh", scripts / "screenshot-all.sh")
if not shutil.which("magick"):  # ImageMagick 6
    (bin_ / "magick").write_text('#!/bin/sh\nif [ "$1" = identify ]; then shift; exec identify "$@"; fi\nexec convert "$@"\n'); (bin_ / "magick").chmod(0o755)
def files(): return sorted((home / "Documents/imagenes/screenshots").glob("*.png"))
def size(f): return Image.open(f).size
def indicators():
    # Un nodo de vídeo con el nombre que le pone el portal de Hyprland.
    q = sp.Popen(["pw-cli", "-m", "create-node", "adapter", '{ factory.name=support.null-audio-sink node.name=xdph-streaming-1 media.class=Stream/Output/Video object.linger=false }'], stdin=sp.PIPE, stdout=sp.DEVNULL)
    check("pantalla compartida", lambda: "󰹑" in texts("bar"), 4); shot("compartida"); q.terminate(); q.wait(); check("se va", lambda: "󰹑" not in texts("bar"), 4)
def six():
    check("cinco escritorios", lambda: "6" not in texts("bar")); sp.run(["swaymsg", "-q", "create_output"])
    ctl = open(R + "/hypr.ctl", "w"); ctl.write("outputs\n"); ctl.flush(); check("seis con dos monitores", lambda: "6" in texts("bar"), 3); shot("dos-monitores")
    sp.run(["swaymsg", "-q", "output", "HEADLESS-2", "unplug"]); time.sleep(.5); ctl.write("outputs\n"); ctl.flush(); time.sleep(.5)
def real():
    ipc("shell", "toggleScreenshotMenu"); time.sleep(.8); do("move 300 300"); do("down left"); do("move 500 400"); do("move 700 500"); do("up left")
    check("región guardada", lambda: len(files()) == 1, 4); time.sleep(.4); check("tamaño de la región", lambda: size(files()[0]) == (round(400 * SC), round(200 * SC)))
    check("en el portapapeles", lambda: sp.run(["wl-paste"], capture_output=True).stdout == files()[0].read_bytes(), 3); check("avisa", lambda: "Screenshot copied" in texts("toasts"), 3); shot("capturada")
def whole():
    ipc("shell", "toggleScreenshotMenu"); time.sleep(.8); key("Return"); check("pantalla entera", lambda: len(files()) == 2 and size(files()[1]) == (1920, 1200), 5)
def everything():
    ipc("shell", "toggleScreenshotMenu"); time.sleep(.8); key("a"); check("todos los monitores", lambda: len(files()) == 3, 5)
step(indicators)
step(real)
step(whole)
step(everything)
step(six)
