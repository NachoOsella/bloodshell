# bloodshell

Shells de escritorio para Wayland: barras, menús, notificaciones y overlays. El motor está en
[Blood](https://github.com/anomalyco/blood); la configuración, en Lua. Para tener otra barra se
cambia el Lua, sin recompilar.

```lua
window {
  name = "bar", each = "monitor", anchor = { "top", "left", "right" }, height = 30, reserve = true,
  view = function(monitor)
    return row { h = 30, pad_x = 12, bg = "#2e3440", text { "Hola" }, spacer(), text { time.format("%H:%M") } }
  end,
}
```

Anda en Hyprland, Sway y niri, y trae servicios para escritorios, sonido, red, Bluetooth, batería, medios,
notificaciones y bandeja, entre otros. Cada uno corre solo mientras algo lo muestra.

```sh
tools/build.sh
build/bloodshell run examples/completa
```

Qué instalar antes y cómo armar la primera barra: **[empezar](docs/empezar.md)**.

## Documentación

- [API de Lua](docs/api.md): ventanas, widgets y servicios, cada uno con un ejemplo.
- [Ejemplos](examples): `minima`, `completa` y `sway`.
- [Estado](docs/estado.md): qué anda, qué falta y con qué se probó.
- [Decisiones](docs/decisiones.md): qué se eligió y qué se midió para elegirlo.
- [Capas de C](docs/ffi.md): qué hay en C y por qué.

## Desarrollo

`tools/ci.sh` revisa, prueba, compila, y comprueba los ejemplos y la documentación: tiene que pasar antes de
cada commit. Necesita además `shellcheck`. Las pruebas integrales están en `tests/`, y cada una corre en un
Sway sin pantalla:

```sh
tests/todas.sh                 # o una sola: bench/lib/session.sh 1 bash tests/system/run.sh
```

`engine/` tiene el motor, `vendor/lua` la máquina de Lua, `protocols/` los XML de Wayland y `bench/` el banco
de rendimiento. El motor es MIT.
