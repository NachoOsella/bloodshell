# Capas de C

Todo lo que decide algo está en Blood. En C queda solo lo que Blood no puede expresar o ya existe
como biblioteca. Blood ve estas capas en `engine/sys/native.blood`.

| Archivo | Biblioteca | Por qué está en C |
| --- | --- | --- |
| `engine/csrc/wl.c` | libwayland-client, xkbcommon | libwayland avisa con tablas de callbacks y funciones variádicas, que el FFI de Blood no expresa. Traduce todo a una cola de eventos planos que Blood lee de a uno. También crea los `memfd` de los buffers. Con `ext-session-lock` pide el bloqueo y crea sus superficies; `bs_lock_end`, que desbloquea, se llama desde un solo lugar de `engine/app/lock.blood`. |
| `engine/csrc/text.c` | FreeType, HarfBuzz, fontconfig | Son structs grandes con punteros internos. Expone abrir una fuente, medir, formar una línea y copiar un glifo. |
| `engine/csrc/sys.c` | libc | Crear procesos con tuberías y `pidfd`, sockets Unix, `inotify`, `timerfd` de reloj de pared, espacio en disco, el nombre de un usuario (NSS) y escribir una contraseña borrando la copia (`explicit_bzero`: un borrado común lo puede sacar el compilador). Son llamadas del sistema con structs y macros de C; se devuelven descriptores y números. Quién los espera y qué se hace con ellos se decide en Blood. |
| `engine/csrc/net.c` | libc | Aviso del kernel cuando cambia una interfaz, una dirección o una ruta (`rtnetlink`) y la dirección IPv4 de una interfaz: `socket`, `bind` e `ioctl` con structs de C. Qué se publica se decide en Blood. |
| `engine/csrc/capture.c` | libwayland-client | Copia un monitor con `ext-image-copy-capture` o `wlr-screencopy`. Va en C por los callbacks y porque escribir seis millones de píxeles a un archivo no pasa así por Blood. |
| `engine/csrc/audio.c` | libpipewire | Su API son macros, tablas de callbacks y un formato binario propio (SPA). Guarda los nodos de audio y su volumen, y Blood los lee de a uno. Se abre con `dlopen` cuando la config lee `audio`: nadie más paga su memoria y el motor arranca sin PipeWire. Compilar pide sus cabeceras. |
| `engine/csrc/clipboard.c` | libwayland-client | `wlr-data-control`: los mismos callbacks que `wl.c`. Pasa descriptores; Blood los lee y escribe sin bloquear. Se conecta al protocolo recién cuando alguien lee o copia. |
| `engine/csrc/windows.c` | libwayland-client | `wlr-foreign-toplevel-management`, por lo mismo. Guarda título, programa, foco y monitores de cada ventana ajena mientras alguien lea `windows`. |
| `engine/csrc/auth.c` | libpam (`dlopen`) | La contraseña del bloqueo y quien la comprueba. Va en C por dos motivos: PAM pregunta con un callback y structs con punteros, y en Blood cada texto se copia y se suelta sin borrar. Acá las letras van de la tecla a una página fija (`mlock`, fuera de los volcados), de ahí a la tubería, y se pisa con ceros; Blood ve solo cuántas son. `bs_auth_run` corre en otro proceso. La ABI de PAM está declarada en el archivo, así compilar no pide sus cabeceras. |
| `engine/csrc/gen/` | wayland-scanner | Código generado de `protocols/*.xml` con `protocols/generate.sh`. |

Reglas: ninguna función de C guarda punteros a memoria de Blood, los textos viajan con su largo, y
los errores vuelven como números. El dibujo, la comparación de árboles y el daño son de Blood.
