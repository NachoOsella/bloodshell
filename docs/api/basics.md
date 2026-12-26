# Base

## Procesos

```lua
exec("notify-send Hola")
exec({ "date", "+%s" }, function(out, code, err) print(out, code) end)
local job = spawn { cmd = { "cat" }, stdin = true, on_line = function(line) print(line) end }
job:write("hola\n")
job:close()
```

| | |
| --- | --- |
| `exec(orden, f)` | La orden es una lista de argumentos o una línea de shell. Con `f(salida, código, errores)` espera a que termine; sin ella, la larga y sigue. |
| `spawn { cmd, on_line, on_exit, input, stdin }` | `on_line(línea)` a medida que escribe; `on_exit(salida, código, errores)` al final. `input` es texto que se le manda; con `stdin = true` la entrada queda abierta. Devuelve algo con `write(texto)`, `close()` y `signal(número)`. |

## Tiempo

```lua
local again = timer { every = 5000, run = function() print("cada 5 segundos") end }
timer(12000, function() again:stop() end)
animate { from = 0, to = 100, ms = 300, step = function(v) print(v) end }
window { name = "clock", view = function() return text { time.format("%H:%M") } end }
```

| | |
| --- | --- |
| `timer(ms, f)` | Una vez. `timer { every = ms, run = f }` se repite. Tiene `stop()`. |
| `animate { from, to, ms, ease, step, done }` | Llama a `step(valor)` una vez por cuadro. Tiene `stop()`. Para mover un nodo alcanza con su propiedad `animate`. |
| `time.format(formato, segundos)` | Sin `segundos`, la hora de ahora: en una vista se actualiza sola, por segundo si el formato los muestra y si no por minuto. |
| `time.date(segundos)` | `{ year, month, day, hour, min, sec, weekday, yday }`. `weekday` va de 1, lunes, a 7. En una vista se actualiza por minuto. |
| `time.now()` | Segundos desde 1970, con decimales. |
| `time.epoch(año, mes, día, hora, minuto)` | Los segundos de una fecha local. |

`time.format` entiende `%H %M %S %I %p %d %e %m %y %Y %F %T %V`, sin cero adelante `%-H %-I %-d %-m`, y los
nombres en inglés `%a %A %b %B`. Para nombrar días y meses en otro idioma está `time.date`.

## Archivos

```lua
file.write(env.XDG_RUNTIME_DIR .. "/nota.txt", "hola")
file.read("/etc/hostname", function(content) print(content) end)
local note = file.watch(env.XDG_RUNTIME_DIR .. "/nota.txt", function(content) print(content) end)
note.stop()
```

| | |
| --- | --- |
| `file.read(ruta, f)` | `f(texto)`, o `nil` si no se puede leer. |
| `file.write(ruta, texto)` | Lo reemplaza entero. |
| `file.watch(ruta, f)` | `f(texto)` ahora y cada vez que cambia. Devuelve algo con `stop()`. |

## Órdenes desde afuera

```lua
ipc.on("menu", "toggle", function(name) return "abierto: " .. (name or "ninguno") end)
```

| | |
| --- | --- |
| `ipc.on(grupo, función, f)` | La llama `bloodshell ipc call menu toggle red`. Los argumentos llegan como texto y lo que devuelve se imprime. Sirve para los atajos de teclado del compositor. |

## Lo demás

```lua
local w, h = image_size("/usr/share/pixmaps/debian-logo.png")
print(env.HOME, w, h, json.decode('{ "a": [1, 2] }').a[1])
capture("eDP-1", env.XDG_RUNTIME_DIR .. "/pantalla.ppm", function(ok) print(ok) end)
idle_inhibit(false)
```

| | |
| --- | --- |
| `env.HOME` | Las variables de entorno. `nil` la que falte. |
| `json.decode(texto)` | `nil` si está mal escrito. |
| `image_size(ruta)` | Ancho y alto, o 0, 0. |
| `capture(monitor, ruta, f)` | Guarda en PPM lo que se ve en un monitor y avisa con `f(ok)`. |
| `idle_inhibit(sí)` | Mientras esté en `true` la pantalla no se apaga ni se bloquea sola. Necesita una ventana abierta. |
| `require(módulo)` | Otro archivo de la config: [cómo se buscan](../api.md). |
