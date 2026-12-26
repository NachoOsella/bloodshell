#!/usr/bin/env bash
# brightness: con una carpeta falsa en lugar de /sys/class/backlight, con y sin permiso de escritura.
# shellcheck source=tests/lib.sh
source "$(dirname "$0")/../lib.sh"
export BLOODSHELL_BACKLIGHT=$XDG_RUNTIME_DIR/luz
dev=$BLOODSHELL_BACKLIGHT/falsa
mkdir -p "$dev" "$XDG_RUNTIME_DIR/bin"
echo 400 > "$dev/max_brightness"
echo 100 > "$dev/brightness"
# Sin permiso el servicio llama a este programa, que anota cuántas veces corrió.
cat > "$XDG_RUNTIME_DIR/bin/brightnessctl" <<'X'
#!/bin/sh
[ "$*" = "-q -c backlight -d falsa set $7" ] || exit 3
echo x >> "$XDG_RUNTIME_DIR/veces"
sleep 0.02
chmod u+w "$BLOODSHELL_BACKLIGHT/falsa/brightness"
echo "$7" > "$BLOODSHELL_BACKLIGHT/falsa/brightness"
chmod a-w "$BLOODSHELL_BACKLIGHT/falsa/brightness"
X
chmod +x "$XDG_RUNTIME_DIR/bin/brightnessctl"
export PATH=$XDG_RUNTIME_DIR/bin:$PATH
start "$root/tests/brightness"
check "lee" "true 25*" "$(call get)"
echo 300 > "$dev/brightness"
until_is "se entera de un cambio ajeno" "true 75*" call get
call set 50
until_is "escribe" "200" cat "$dev/brightness"
call set 0
until_is "no apaga la pantalla" "4" cat "$dev/brightness"
kill "$pid"; wait "$pid" 2>/dev/null

chmod a-w "$dev/brightness"
setpriv --bounding-set=-dac_override,-dac_read_search "$bs" run "$root/tests/brightness" 2>"$XDG_RUNTIME_DIR/bs.log" & pid=$!
sleep 0.5
call drag
until_is "sin permiso usa brightnessctl" "240" cat "$dev/brightness"
check "y junta los pedidos de un arrastre" "2" "$(wc -l < "$XDG_RUNTIME_DIR/veces")"
printf '#!/bin/sh\nexit 1\n' > "$XDG_RUNTIME_DIR/bin/brightnessctl"
call set 90
until_is "si tampoco puede, avisa y vuelve al real" "true 60 no se pudo*" call get
finish
