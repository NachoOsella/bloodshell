<p align="center">
  <img src="docs/cover/header.svg" width="920" alt="bloodshell: barras, menús, avisos y overlays para Wayland. Motor en Blood, configuración en Lua.">
</p>

<p align="center">
  <a href="docs/getting-started.md">Empezar</a> ·
  <a href="docs/api.md">API</a> ·
  <a href="examples">Ejemplos</a> ·
  <a href="docs/benchmarks.md">Benchmarks</a> ·
  <a href="docs/status.md">Estado</a>
</p>

bloodshell es un toolkit para armar el escritorio en Wayland: la barra, los menús, las notificaciones, los
indicadores de volumen y brillo, el lanzador. La interfaz se escribe en Lua y se ve al guardar, sin compilar. El
motor es un solo binario, escrito en [Blood](https://github.com/anomalyco/blood).

<p align="center">
  <img src="docs/cover/bar.png" width="920" alt="Una barra con escritorios, música, estado y hora; debajo, el menú de música y dos notificaciones.">
</p>

## Rendimiento

<p align="center">
  <img src="docs/benchmarks/overview.svg" width="920" alt="Memoria, arranque, CPU y tiempo de apertura de menús de bloodshell contra Quickshell. Los números están en docs/benchmarks.md.">
</p>

Las dos barras muestran lo mismo, en la misma máquina y alternando el orden. La config completa es una de uso
diario: la de Quickshell sin modificar y la misma pasada a bloodshell. La comparación es contra el mejor de los dos
modos de Quickshell, OpenGL y Vulkan.

<!-- alcance -->
> [!NOTE]
> Son números **preliminares**, de pocas repeticiones, y **medidos sin placa de video**: Quickshell 0.3.2 dibujó por
> software, que es su peor caso. Con GPU, la diferencia de CPU puede ser menor. Las tablas, el método y los datos
> crudos están en [benchmarks](docs/benchmarks.md).
<!-- /alcance -->

Para medirlo en tu máquina, sin tocar la sesión abierta:

```sh
bench/run --quick --gpu --only minimal --out bench/results/mi-maquina.jsonl
bench/report.py bench/results/mi-maquina.jsonl
```

## Instalar

Hace falta un compositor con `wlr-layer-shell` y Blood 0.0.23. En Arch:

```sh
sudo pacman -S --needed wayland libxkbcommon freetype2 harfbuzz fontconfig libpipewire gcc pkgconf python
git clone https://github.com/NachoOsella/bloodshell && cd bloodshell
tools/build.sh
sudo install -m755 build/bloodshell /usr/local/bin/bloodshell
```

Y para verlo andar:

```sh
bloodshell run examples/full
```

## Una barra

Esto, en `~/.config/bloodshell/init.lua`, es una barra entera en cada monitor:

```lua
defaults { font = "sans-serif", size = 13, color = "#d8dee9" }

window {
  name = "bar", each = "monitor", anchor = { "top", "left", "right" }, height = 30, reserve = true,
  view = function(monitor)
    return bar_layout {
      h = 30, pad_x = 12, bg = "#2e3440",
      left = text { wm.window.title, max_w = 400 },
      center = text { time.format("%H:%M"), weight = 600 },
      right = battery.available and text { battery.percent .. "%" } or nil,
    }
  end,
}
```

No hay suscripciones ni refrescos: el motor anota qué datos leyó cada vista y rehace solo esa cuando cambian. Leer
`battery` prende el servicio de batería; si nadie lo lee, no corre.

[Empezar](docs/getting-started.md) sigue desde acá: estado propio, botones, atajos y arranque con el escritorio.

## Qué trae

- **Ventanas.** Barras, menús que se cierran al hacer clic afuera, overlays y avisos, por monitor, con escala
  fraccionaria nativa.
- **Widgets.** Filas, columnas, listas, campos de texto, deslizadores, imágenes, íconos SVG, gráficos y
  animaciones.
- **Escritorio.** Escritorios y ventanas de Hyprland, Sway y niri.
- **Equipo.** Sonido, brillo, batería, red, Bluetooth, CPU, memoria y discos.
- **Programas.** Notificaciones, bandeja, reproductores de música, lanzador, portapapeles, captura de pantalla y
  permisos de polkit.
- **Recarga en vivo.** Se ve al guardar. Si la config nueva falla sigue la anterior, con el archivo y la línea del
  error en pantalla.
- **Fallas contenidas.** Un error o un bucle infinito en una vista no tira a las demás.

<p align="center">
  <img src="docs/cover/menus.png" width="920" alt="Tres menús: centro de control, red y sonido.">
</p>

## Cómo rinde

- **Un proceso y un bucle.** Nada se consulta cada tanto si el sistema puede avisar. Sin cambios no hay cuadro.
- **Se dibuja con la CPU**, en memoria compartida. No carga un controlador de video para mostrar texto.
- **Se repinta lo que cambió.** Un número nuevo cuesta el rectángulo de ese número, no la barra.
- **Las animaciones van al ritmo del monitor**, y al terminar no queda nada despierto.

Cada elección, con lo que se midió para tomarla, está en [decisiones](docs/decisions.md).

## Órdenes

| | |
| --- | --- |
| `bloodshell run [carpeta]` | Corre la config. Sin carpeta, `~/.config/bloodshell`. |
| `bloodshell check [carpeta]` | La prueba sin abrir ventanas. |
| `bloodshell reload` | La vuelve a leer. |
| `bloodshell ipc call <grupo> <función>` | Llama a una función de la config, por ejemplo desde un atajo. |
| `bloodshell inspect` | El árbol de cada ventana, con medidas. |
| `bloodshell stats` | Cuadros, píxeles, memoria y tiempo de Lua por ventana. |

## Compatibilidad

| Compositor | |
| --- | --- |
| Sway | Es donde corren todas las pruebas. |
| Hyprland | Servicio completo, probado contra un Hyprland simulado. Falta en uno real. |
| niri | Experimental: escritorios, ventana activa y monitores. |

> [!WARNING]
> bloodshell es nuevo, y Blood está en pre-alpha. La API de Lua puede cambiar entre versiones. Qué está probado, con
> qué y qué falta: [estado](docs/status.md).

## Documentación

- [Empezar](docs/getting-started.md): instalar, la primera barra y qué hacer cuando algo no sale.
- [API de Lua](docs/api.md): ventanas, widgets y servicios, cada uno con un ejemplo que se prueba solo.
- [Ejemplos](examples): `minimal`, `full` y `sway`.
- [Benchmarks](docs/benchmarks.md) · [Decisiones](docs/decisions.md) · [Capas de C](docs/ffi.md) · [Estado](docs/status.md)

## Colaborar

Un error se resuelve antes con la versión del compositor, la salida de `bloodshell run` y la config más corta que
lo repita. Si es de dibujo, sumá `bloodshell inspect`.

Antes de cada commit tienen que pasar los dos; necesitan además `shellcheck` y `sway`:

```sh
tools/ci.sh        # revisa, prueba, compila y comprueba ejemplos y documentación
tests/all.sh     # pruebas integrales, cada una en un Sway sin pantalla
```

El motor está en `engine/`, la máquina de Lua en `vendor/lua` y el banco de rendimiento en `bench/`.

## Licencia

[MIT](LICENSE). Las tipografías de los gráficos, en `bench/fonts`, son OFL.
