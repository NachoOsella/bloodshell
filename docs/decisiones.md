# Decisiones

Cada una dice qué se eligió, qué se midió y qué quedaría por revisar.

## Las partes de una vista que cambian van en `component`

La VM de Lua de Blood es el gasto principal: en la barra mínima con 10 cambios por segundo, cerca
del 70 % de las instrucciones (callgrind) son del intérprete, no del dibujo. Volver a ejecutar la
barra entera costaba 0,78 % de CPU; con los números y el contador en `component`, 0,55 %.

## Los nodos no se copian

Los constructores (`row`, `text`...) marcan y devuelven la misma tabla que escribió la config, y
Blood aplana listas y saltea `false`/`nil` al convertir. Con eso la barra mínima bajó de 0,55 % a
0,51 % de CPU. La contra: no se puede usar la misma tabla en dos lugares del árbol.

## Un lienzo propio más dos o tres buffers

El dibujo va a un lienzo en memoria común y de ahí se copian al buffer libre solo los rectángulos que
le faltan. Leer de memoria compartida para mezclar transparencias obligaría a volver a dibujar en
cada buffer lo que cambió en el anterior. Cuesta un buffer más de memoria por ventana.

## Hover y animaciones no pasan por Lua

Los colores de hover, apretado y las transiciones se resuelven en Blood sobre el árbol ya convertido.
Mover el puntero o avanzar un cuadro no ejecuta la config.

## Quickshell de referencia en el contenedor

Los hosts de Arch están bloqueados donde se desarrolla, así que se compara contra Quickshell 0.3.2
de Nixpkgs, la misma versión. No es el paquete de Arch y el dibujo es por software: esos números
orientan. Los que valen se sacan con `bench/run` en la máquina con la Intel Arc.

## `pkg/lua` va copiado en `vendor/lua`

El paquete de la 0.0.23 no guarda en qué línea está cada instrucción, y sin eso un error de la config
no puede decir dónde fue. La copia agrega líneas y nombre de archivo a los errores, y hace que
`error(mensaje, nivel)` respete el nivel. Los cambios están listados en `vendor/lua/README.md`; se
puede volver al paquete original cuando Blood lo traiga.

## Una config nueva no hereda el `state` de la anterior

Al recargar se crea una máquina de Lua limpia. Pasar el estado viejo exigiría adivinar qué valores
siguen teniendo sentido con el código nuevo. Lo que publican los servicios sí se conserva, y las
ventanas que siguen existiendo reusan su superficie, así que no parpadean.

## El sonido se mira con libpipewire y se cambia con `wpctl`

Con dos salidas y un micrófono virtuales, 200 cambios de volumen seguidos:

| | Memoria (PSS) | CPU por cambio | Datos por cambio |
| --- | --- | --- | --- |
| `pw-dump --monitor` | 1,8 a 2,5 MB, en otro proceso | 0,6 ms, más leer el JSON | 12 KB |
| `csrc/audio.c` | 0,6 a 1,3 MB, en el mismo | 0,4 ms con todo | nada que interpretar |

Una placa real publica bastante más que un nodo virtual, y `pw-dump` repite el objeto entero en cada
cambio. Los pedidos sí van por `wpctl`: tarda unos 7 ms, sabe cuándo el volumen se guarda en la placa y
no en el nodo, y se corre de a uno, así que arrastrar un control no acumula procesos.

## El portapapeles usa `wlr-data-control` y no `wl-clipboard`

`wl-paste --watch` es un proceso más todo el tiempo y otro por cada cosa copiada, y `wl-copy` deja uno
sirviendo el texto. Pesan poco (0,2 a 0,3 MB cada uno), pero con el protocolo son 100 líneas de C, ningún
proceso y una dependencia menos. Lo copiado sigue disponible al cerrar el menú porque lo sirve
bloodshell; a cambio, si bloodshell se cierra se pierde lo último que se copió desde él. Se usa `wlr-` y
no `ext-data-control` porque lo tienen Hyprland, niri y Sway 1.9; el nuevo falta en el último.

## El clic afuera de un menú se espera en una superficie transparente

Hyprland tiene su propio pedido (`hyprland-focus-grab`). En Sway y niri, mientras hay un menú con teclado
abierto, cada monitor lleva atrás una superficie de un píxel estirada en la capa de la barra, sin
tapar las barras que apartan lugar. `xdg_popup.grab` haría lo mismo sin superficies, pero solo vale
con un clic o una tecla recién recibidos, y un menú también se abre por IPC.

## Con la pantalla bloqueada, Lua no ve la contraseña ni puede desbloquear

El campo se dibuja donde diga la config, pero las teclas van del compositor a una página de memoria de C y
de ahí a un proceso aparte que usa PAM. Lua recibe el estado y nada más, así que ningún error suyo puede
filtrarla ni abrir la sesión. La contra: no se puede hacer un campo propio que reaccione a cada letra.

El resultado es el código de salida de ese proceso y no un texto. La primera versión leía "SUCCESS" de la
tubería, y cualquier programa de la misma persona podía escribirlo por `/proc/PID/fd` y desbloquear.

Se usa el servicio `login` de PAM, que ya existe en todos lados: uno propio obligaría a instalar un archivo
en `/etc`. Si falta algo para poder comprobar la contraseña no se bloquea, y se avisa: es peor quedar afuera.
