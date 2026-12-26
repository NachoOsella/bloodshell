# API de Lua

La config es una carpeta con `init.lua`. Es Lua 5.1 sin `io`, `os`, `load` ni corrutinas, así que no puede
trabar al motor esperando algo: para lo de afuera están los [procesos y archivos](api/basics.md).

- `require("theme")` carga `theme.lua` de esa carpeta y `require("bar.clock")`, `bar/clock.lua`. Con
  `require("menus." .. nombre)` entra la carpeta entera.
- Al guardar se recarga sola. Si algo falla sigue la anterior y el error sale en pantalla, con archivo y línea.
- `bloodshell check carpeta` la revisa sin abrir ventanas.

Para la primera barra: [empezar](getting-started.md). Configs enteras: [`examples/`](../examples).

| Página | Qué hay |
| --- | --- |
| [Ventanas](api/windows.md) | `window`, `popup`, `overlay` y `toast_stack` |
| [Estado](api/state.md) | `state`, `component`, `remember`, `watch`, `defaults` |
| [Nodos](api/nodes.md) | Medidas, colores, animación y eventos que acepta cualquier nodo |
| [Widgets](api/widgets.md) | `row`, `text`, `button`, `slider`, `input`, `list` y los demás |
| [Base](api/basics.md) | Procesos, archivos, tiempo, IPC y utilidades |
| [Servicios](api/services.md) | Cómo se usan todos, y cuál está en qué página |
| [Sistema](api/system.md) | `system`, `brightness`, `battery`, `power` |
| [Sonido](api/sound.md) | `audio`, `media` |
| [Red](api/network.md) | `network`, `bluetooth` |
| [Programas](api/programs.md) | `apps`, `clipboard`, `notifications`, `tray` |
| [Compositor](api/compositor.md) | `wm`, `windows`, `hypr` |
| [Permisos](api/permissions.md) | `polkit`: la ventana que pide la contraseña de administrador |
| [Bloqueo](api/lock.md) | `lock_screen`, `session_lock` y `lock`. Experimental y apagado |

`tools/docs.py` compara estas páginas con el motor y corre sus ejemplos: lo que figura existe, y lo que
existe figura.
