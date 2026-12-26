# Bloqueo de pantalla

**Experimental y apagado.** Sin un `lock_screen` con `experimental = true` nada de esto existe. No pasó
por una auditoría ni se probó en Hyprland. Antes de confiar en él: probalo con otra terminal abierta en un
TTY (`Ctrl+Alt+F3`), y leé [cómo salir](#si-bloodshell-se-cae).

```lua
lock_screen {
  experimental = true,
  view = function(monitor)                       -- una por monitor, a pantalla completa
    return col { align = "center", justify = "center", gap = 12, bg = "#1d2021",
      text { time.format("%H:%M"), size = 64 },
      input { w = 280, h = 36, grow = 0, bg = "#282828", placeholder = lock.prompt },
      text { lock.checking and "Comprobando..." or lock.error ~= "" and lock.error or lock.info },
    }
  end,
}
ipc.on("lock", "now", session_lock)              -- bloodshell ipc call lock now
```

`session_lock()` bloquea. No hay función para desbloquear: se desbloquea solo cuando PAM acepta la contraseña.

## `lock`

| Campo | Qué es |
| --- | --- |
| `active` | Se pidió bloquear: desde ahí hasta que se abre |
| `locked` | El compositor confirmó que tapó todos los monitores |
| `checking` | Se apretó Enter y se está comprobando |
| `prompt` | Lo que pregunta PAM, casi siempre `Password:` |
| `error`, `info` | Lo último que avisó. También por qué no se pudo bloquear |

Bloquear lleva un momento y puede fallar. Para suspender hay que esperar la confirmación:

```lua
watch(function() return lock.locked end, function(si) if si and suspender then exec("systemctl suspend") end end)
```

## El campo

Adentro de `lock_screen`, cualquier `input` muestra la contraseña con puntos, uno por letra. No llama a
`on_change` ni a `on_submit`, no se copia ni se pega, y la config nunca recibe el texto. No hace falta
enfocarlo: mientras está bloqueado, todas las teclas van ahí, en cualquier monitor y aunque la vista no
tenga campo. Enter comprueba, Escape y `Ctrl+U` borran todo.

- Un monitor que se conecta con la sesión bloqueada recibe su vista. Hasta que se dibuja, lo tapa el compositor.
- Si la vista falla, o al recargar desaparece `lock_screen`, se ve una pantalla negra con el campo.
- La vista se dibuja sobre negro: un fondo transparente no deja ver lo que hay detrás.
- Los botones de la vista funcionan sin contraseña. Lo que pongas ahí lo puede tocar cualquiera.

## Cómo comprueba

Un proceso aparte (`bloodshell verify-password`) usa el servicio `login` de PAM con el usuario de la
sesión, y desbloquea solo si termina con código 0. No se crea ni se toca nada en `/etc`. Rigen las reglas de
`login`: si cuenta intentos fallidos (`pam_faillock`), equivocarse acá también cuenta. Una cuenta sin
contraseña se desbloquea sola.

La contraseña va por una tubería y se borra apenas se manda. No está en `stats`, `inspect`, registros,
argumentos ni variables, y no llega a Lua.

`session_lock()` no bloquea, y lo dice en `lock.error` y en el registro, si al compositor le falta
`ext-session-lock-v1` o la escala fraccionaria, si no está `libpam.so.0` o el servicio `login`, o si ya hay
otro programa bloqueando.

## Si bloodshell se cae

**La sesión queda bloqueada.** Lo pide el protocolo, y es a propósito: un programa que se cae no puede ser
una forma de entrar. Reiniciar bloodshell tampoco la abre. Para salir, entrá con tu usuario en otro TTY y:

- **Sway** acepta otro bloqueador en lugar del que murió. Con el número de `ls $XDG_RUNTIME_DIR/wayland-*`:
  `WAYLAND_DISPLAY=wayland-1 swaylock`, y desbloqueá ahí. También sirve bloodshell: si no volvió a
  arrancar, `WAYLAND_DISPLAY=wayland-1 bloodshell run &`, y después
  `WAYLAND_DISPLAY=wayland-1 bloodshell ipc call lock now`.
- **Hyprland** lo rechaza salvo que `misc:allow_session_lock_restore` esté activo. Se puede prender desde el
  TTY: `hyprctl --instance 0 'keyword misc:allow_session_lock_restore 1'`, y después
  `hyprctl --instance 0 'dispatch exec hyprlock'`. Sin probar acá.
- Si nada de eso anda, `loginctl terminate-session ID` cierra la sesión, con lo que no estuviera guardado.

## Límites

- **Teclas muertas:** una letra que se escribe con dos teclas (`´` y después `a`) no entra, ni acá ni en los
  demás `input`. Si tu contraseña tiene una, no uses este bloqueo. La `ñ` con tecla propia anda.
- Protege de quien se sienta a la máquina, no de un programa que ya corre con tu usuario: ese puede leer el
  teclado del proceso o reemplazar bloodshell.
- Con huella digital, PAM puede no preguntar la contraseña hasta que venza el tiempo del lector. Lo que
  escribas mientras tanto se manda cuando pregunte.

## Pruebas

`tests/lock/run.sh` corre en un Sway sin pantalla con el PAM de verdad y una política falsa montada sobre
`/etc/pam.d` en un espacio propio (`unshare`): el sistema no se entera, y el binario no tiene ninguna opción
ni variable que active un verificador falso.
