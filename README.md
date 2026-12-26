# bloodshell

Shells de escritorio para Wayland: barras, menús, notificaciones y overlays. El motor está en
[Blood](https://github.com/anomalyco/blood); la configuración, en Lua. Para tener otra barra se
cambia el Lua, sin recompilar.

## Compilar

Hace falta Blood 0.0.23 y, en Arch: `wayland libxkbcommon freetype2 harfbuzz fontconfig libpipewire gcc pkgconf`.

```sh
tools/ci.sh                     # revisa, prueba y deja el binario en build/bloodshell
build/bloodshell run ~/.config/bloodshell
```

## Pruebas

`tools/ci.sh` corre las unitarias. Las integrales están en `tests/`, cada una con su config y en un
Sway sin pantalla: `bench/lib/session.sh 1 bash tests/system/run.sh`.

## Documentación

- [Estado](docs/estado.md): qué anda, qué falta y con qué se probó.
- [Decisiones](docs/decisiones.md): qué se eligió y qué se midió para elegirlo.
- [Capas de C](docs/ffi.md): qué hay en C y por qué.

El motor es MIT. `engine/` tiene el código, `bench/` el banco de pruebas y `protocols/` los XML de Wayland.
