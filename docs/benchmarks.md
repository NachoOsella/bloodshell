# Benchmarks

Quickshell contra bloodshell con el mismo contenido, en la misma máquina y alternando el orden.

<!-- resumen -->

## Cómo repetirlo

```sh
tools/build.sh
bench/run --dots ~/DotFiles-V4 --gpu --out bench/results/mi-maquina.jsonl
bench/report.py --docs bench/results/mi-maquina.jsonl
```

Tarda unas tres horas y media. Si se corta, el mismo comando sigue donde quedó; `--quick` da una idea en 15 minutos.
En Arch hace falta:

```sh
sudo pacman -S --needed sway grim wayland-protocols python-dbus python-gobject python-pillow libnotify quickshell
```

No toca la sesión abierta ni el Quickshell en uso: cada corrida levanta su compositor sin pantalla, sus buses de
D-Bus, su PipeWire y una computadora de mentira ([bench/world](../bench/world)) con batería, Wi-Fi, Bluetooth,
reproductor y escritorios de Hyprland. Así las dos barras muestran lo mismo en todas las corridas.

`--hyprland` usa un Hyprland anidado en vez de Sway, para medir también lo que gasta él. **No se pudo probar:** el
contenedor donde se hizo el motor no tiene placa de video y Hyprland no arranca. Si el monitor no queda como se
pidió, la corrida corta y lo dice.

## Cómo se mide

- **Contenido.** La barra mínima tiene 25 elementos y es la misma en los dos. La config completa es la de los
  dotfiles: la de Quickshell sin tocar y la de `bloodshell/`.
- **Arranque.** Un programa aparte mira un píxel de la pantalla y anota cuándo cambia. No depende de lo que diga
  la barra. La primera ronda llena las cachés de los dos y no se cuenta.
- **CPU.** Reloj de CPU del proceso y de sus hijos, también los que nacen y mueren en el medio.
- **Memoria.** PSS y privada, sumando los hijos.
- **10 y 60 cambios por segundo.** La barra mínima cambia un contador. La completa cambia de escritorio, que en
  las dos dispara la misma animación.
- **Menús.** Un puntero virtual hace clic en la pastilla, o se corre el mismo comando que corre un atajo. Se cuenta
  hasta el primer píxel distinto. En pantalla de 60 Hz, entre 0 y 16 ms son esperar el cuadro.
- **Control.** En cada corrida con cambios se comparan capturas: si la barra no cambió en pantalla, queda anotado.
- **Vulkan.** Quickshell se mide con OpenGL, que es lo que usa, y con Vulkan. Las metas se comparan contra el mejor
  de los dos.

<!-- datos -->
<!-- /datos -->
