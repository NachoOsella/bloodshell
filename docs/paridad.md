# Paridad con la config de Quickshell

Compara `bloodshell/` con `quickshell/` de los dotfiles, función por función. La lista sale del
`README.md` y los QML de la config original.

- **Hecha**: probada, hace lo mismo.
- **Distinta**: probada, con una diferencia que se explica.
- **Sin probar**: escrita, pero acá no había con qué comprobarla.

No hay funciones faltantes.

## Cómo se probó

- **Uso:** `tests/config/run.sh DOTFILES` maneja la config con puntero y teclado virtuales y revisa 115 cosas en unos 20 s.
- **Aspecto:** `bench/paridad.sh DOTFILES docs/paridad 1 1.25` saca 19 pantallas de cada una, a la vez y con los mismos datos. Están en [1](paridad/1) y [1.25](paridad/1.25), Quickshell a la izquierda o arriba.
- **Dónde:** Sway 1.12 sin pantalla, con Hyprland, iwd, BlueZ, UPower, perfiles de energía y reproductor de mentira. PipeWire, `cliphist` y `qalc` son los verdaderos.

**Falta correrlo en Hyprland de verdad**, con tu Wi-Fi, tu Bluetooth y tu batería. Las diferencias que podrían aparecer son las que dependen del compositor: foco de los menús, desenfoque del fondo y `hl.dsp.*`.

## Barra

| Función | Estado | Nota |
| --- | --- | --- |
| Escritorios 1 a 5, 1 a 6 con dos monitores, los demás solo en uso | Hecha | vacío, ocupado, activo y urgente |
| Clic y rueda en escritorios | Hecha | se comprobó el pedido que llega al socket de Hyprland |
| Pista con avance, clic, play/pausa y rueda | Hecha | |
| Grabación, pantalla compartida, micrófono en uso y no dormirse | Hecha | |
| Bandeja: clic, medio, derecho y rueda; menús y submenús | Distinta | los íconos que no son cuadrados conservan la proporción; Quickshell los estira |
| Bluetooth, red, volumen, batería, campana, reloj, control y sesión | Hecha | |
| Memoria, solo arriba de 80 % | Sin probar | la máquina de prueba nunca llegó a ese uso |
| Barra por monitor, conectar y desconectar uno | Hecha | |

## Menús

| Función | Estado | Nota |
| --- | --- | --- |
| Uno solo abierto, Escape, Volver y cierre 700 ms después de irse el puntero | Hecha | |
| Clic afuera en los que piden teclado | Sin probar | usa `hyprland-focus-grab-v1`, que Sway no tiene |
| Control: interruptores, volumen, brillo, música, sistema y navegación | Hecha | |
| Red: buscar, conectar con contraseña, desconectar y gráfico | Hecha | sin `iwd-client.py`: habla con iwd por D-Bus |
| Red: olvidar una red | Sin probar | |
| Sonido: volúmenes y elegir salida | Hecha | elegir entrada usa el mismo camino, pero había un solo micrófono |
| Bluetooth: conectar, desconectar y batería | Hecha | emparejar un equipo nuevo está sin probar |
| Energía: batería, perfiles, automático y brillo | Distinta | «Health» muestra 94 %; Quickshell mostraba 9400 % |
| Sistema: CPU, memoria, disco y procesos | Hecha | temperaturas sin probar: el contenedor no tiene sensores |
| Música: avance, controles, aleatorio y repetir | Hecha | |
| Calendario: meses, hoy y semana | Hecha | |
| Notificaciones: grupos, descartar, limpiar y no molestar | Hecha | |
| Sesión: letras L S E R P, y dos toques para reiniciar y apagar | Hecha | |
| Portapapeles: buscar, pegar, borrar e imágenes | Hecha | |
| Calculadora: teclado, botones, historial y copiar | Hecha | |

## Avisos, OSD y captura

| Función | Estado | Nota |
| --- | --- | --- |
| Avisos: hasta tres, acciones, foto, vista previa, urgencia y cuenta regresiva | Hecha | |
| OSD de volumen, micrófono y brillo | Hecha | |
| Captura de región, ventana, pantalla y todo | Hecha | con el `screenshot-all.sh` verdadero: tamaño exacto, portapapeles y aviso |
| Grabación: elegir qué, sonido, micrófono, tiempo y cortar | Distinta | falta probar con `gpu-screen-recorder`, que pide GPU; se usó un sustituto |
| Luz nocturna y no dormirse | Hecha | se comprobó que arranca `hyprsunset` y que se pide el inhibidor |
| Bloqueo con `hyprlock` | Hecha | se comprobó que lo llama |

## IPC

Los 20 nombres de grupo y función son los mismos. En `binds.lua` solo cambia `qs ipc call` por
`bloodshell ipc call`.

## Diferencias de dibujo

- Los textos caen a 1 o 2 píxeles de donde los pone Qt, y los módulos de la barra son 1 o 2 píxeles más angostos.
- En las capturas, la calculadora y el portapapeles muestran el campo enfocado solo en bloodshell. Quickshell le pide el foco a Hyprland y en Sway no lo recibe.
- Las muestras del gráfico de CPU no coinciden porque cada programa mide en su propio momento.
