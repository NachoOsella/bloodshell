# API de Lua

La config es una carpeta con `init.lua`. Es Lua 5.1 sin `io`, `os`, `load` ni corrutinas, así que no puede
trabar al motor esperando algo: para lo de afuera están los [procesos y archivos](api/base.md).

- `require("theme")` carga `theme.lua` de esa carpeta y `require("bar.clock")`, `bar/clock.lua`. Con
  `require("menus." .. nombre)` entra la carpeta entera.
- Al guardar se recarga sola. Si algo falla sigue la anterior y el error sale en pantalla, con archivo y línea.
- `bloodshell check carpeta` la revisa sin abrir ventanas.

Para la primera barra: [empezar](empezar.md). Configs enteras: [`examples/`](../examples).

| Página | Qué hay |
| --- | --- |
| [Ventanas](api/ventanas.md) | `window`, `popup`, `overlay` y `toast_stack` |
| [Estado](api/estado.md) | `state`, `component`, `remember`, `watch`, `defaults` |
| [Nodos](api/nodos.md) | Medidas, colores, animación y eventos que acepta cualquier nodo |
| [Widgets](api/widgets.md) | `row`, `text`, `button`, `slider`, `input`, `list` y los demás |
| [Base](api/base.md) | Procesos, archivos, tiempo, IPC y utilidades |
| [Servicios](api/servicios.md) | Cómo se usan todos, y cuál está en qué página |
| [Sistema](api/sistema.md) | `system`, `brightness`, `battery`, `power` |
| [Sonido](api/sonido.md) | `audio`, `media` |
| [Red](api/red.md) | `network`, `bluetooth` |
| [Programas](api/programas.md) | `apps`, `clipboard`, `notifications`, `tray` |
| [Compositor](api/compositor.md) | `wm`, `windows`, `hypr` |
| [Permisos](api/permisos.md) | `polkit`: la ventana que pide la contraseña de administrador |
| [Bloqueo](api/bloqueo.md) | `lock_screen`, `session_lock` y `lock`. Experimental y apagado |

`tools/docs.py` compara estas páginas con el motor y corre sus ejemplos: lo que figura existe, y lo que
existe figura.
