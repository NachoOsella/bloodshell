# Benchmarks

Quickshell contra bloodshell con el mismo contenido, en la misma máquina y alternando el orden.

<!-- resumen -->
> [!NOTE]
> Lo que sigue es un **ensayo**: 5 arranques y una corrida de cada escenario, a escala 1.25, en un contenedor sin
> placa de video. Quickshell 0.3.2 es el de Nixpkgs, no el paquete de Arch, y dibuja por software, que es su peor caso.
<!-- /resumen -->

## Cómo repetirlo

```sh
tools/build.sh
bench/run --dots ~/DotFiles-V4 --gpu --out bench/results/mi-maquina.jsonl
bench/report.py --docs bench/results/mi-maquina.jsonl
```

Tarda unas tres horas y media. Si se corta, el mismo comando sigue donde quedó; `--quick` da una idea en 15 minutos.
En Arch hace falta:

```sh
sudo pacman -S --needed sway grim wayland-protocols python-dbus python-gobject python-pillow libnotify quickshell
```

Para que `report.py --docs` rehaga además los gráficos: `python-fonttools python-brotli`.

No toca la sesión abierta ni el Quickshell en uso: cada corrida levanta su compositor sin pantalla, sus buses de
D-Bus, su PipeWire y una computadora de mentira ([bench/world](../bench/world)) con batería, Wi-Fi, Bluetooth,
reproductor y escritorios de Hyprland. Así las dos barras muestran lo mismo en todas las corridas.

`--hyprland` usa un Hyprland anidado en vez de Sway, para medir también lo que gasta él. **No se pudo probar:** el
contenedor donde se hizo el motor no tiene placa de video y Hyprland no arranca. Si el monitor no queda como se
pidió, la corrida corta y lo dice.

## Cómo se mide

- **Contenido.** La barra mínima tiene 25 elementos y es la misma en los dos. La config completa es la de los
  dotfiles: la de Quickshell sin tocar y la de `bloodshell/`.
- **Arranque.** Un programa aparte mira un píxel de la pantalla y anota cuándo cambia. No depende de lo que diga
  la barra. La primera ronda llena las cachés de los dos y no se cuenta.
- **CPU.** Reloj de CPU del proceso y de sus hijos, también los que nacen y mueren en el medio.
- **Memoria.** PSS y privada, sumando los hijos.
- **10 y 60 cambios por segundo.** La barra mínima cambia un contador. La completa cambia de escritorio, que en
  las dos dispara la misma animación.
- **Menús.** Un puntero virtual hace clic en la pastilla, o se corre el mismo comando que corre un atajo. Se cuenta
  hasta el primer píxel distinto. En pantalla de 60 Hz, entre 0 y 16 ms son esperar el cuadro.
- **Control.** En cada corrida con cambios se comparan capturas: si la barra no cambió en pantalla, queda anotado.
- **Vulkan.** Quickshell se mide con OpenGL, que es lo que usa, y con Vulkan. Las metas se comparan contra el mejor
  de los dos.

<!-- datos -->

## Metas

| Contenido | Escala | Medida | Meta | bloodshell | Mejor Quickshell | Diferencia | Cumple |
| --- | --- | --- | --- | --- | --- | --- | --- |
| Barra mínima | 1.25 | Memoria (PSS) | 8 veces menos | 9,19 MB | 133 MB (Vulkan) | 14,5 veces menos | sí |
| Barra mínima | 1.25 | Arranque | 4 veces menos | 16,1 ms | 141 ms (Vulkan) | 8,8 veces menos | sí |
| Barra mínima | 1.25 | CPU, 10 cambios/s | 4 veces menos | 0,60 % | 3,00 % (OpenGL) | 5,0 veces menos | sí |
| Barra mínima | 1.25 | CPU en reposo | menos de 0,1 % | 0,00 % | 0,00 % |  | sí |
| Config completa | 1.25 | Memoria (PSS) | 4 veces menos | 12,6 MB | 183 MB (Vulkan) | 14,6 veces menos | sí |
| Config completa | 1.25 | Arranque | 3 veces menos | 32,3 ms | 293 ms (Vulkan) | 9,1 veces menos | sí |
| Config completa | 1.25 | CPU, 10 cambios/s | 3 veces menos | 1,92 % | 15,1 % (OpenGL) | 7,9 veces menos | sí |
| Config completa | 1.25 | CPU en reposo | menos de 0,3 % | 0,03 % | 0,82 % |  | sí |
| Config completa | 1.25 | Abrir un menú con clic, p95 | 30 ms o menos | 18,2 ms | 67,2 ms | 3,7 veces menos | sí |
| Config completa | 1.25 | Abrir un menú con atajo, p95 | 30 ms o menos | 17,9 ms | 95,6 ms | 5,3 veces menos | sí |

![Barra mínima a escala 1.25](benchmarks/minima-1.25.svg)

![Config completa a escala 1.25](benchmarks/completa-1.25.svg)

## Equipo

| Qué | Con qué se midió |
| --- | --- |
| Procesador | Intel(R) Xeon(R) Processor @ 2.60GHz, 4 núcleos |
| Placa de video | ninguna |
| Dibujo de Quickshell y del compositor | software |
| Sistema | Ubuntu 24.04.5 LTS, Linux 6.18.44-fc-v5705 |
| Compositor | sway version 1.12 |
| Quickshell | Quickshell 0.3.2 (revision tag-v0.3.2, distributed by Nixpkgs) |
| bloodshell | c51dd6f con cambios sin guardar |
| Dotfiles | c5360a1 |
| Reposo y cambios por corrida | 10 s y 6 s |
| Fecha | 2026-12-26 04:50 |

## Arranque

Desde que se lanza el programa hasta el primer píxel de la barra en pantalla. Mediana y, entre paréntesis, p95.

| Contenido | Escala | Programa | ms | Mínimo | Máximo | Corridas |
| --- | --- | --- | --- | --- | --- | --- |
| Barra mínima | 1.25 | bloodshell | 16,1 (16,1) | 15,8 | 16,1 | 5 |
| Barra mínima | 1.25 | Piso en C | 16,2 (16,2) | 16,1 | 16,2 | 5 |
| Barra mínima | 1.25 | Quickshell OpenGL | 170 (173) | 159 | 173 | 5 |
| Barra mínima | 1.25 | Quickshell Vulkan | 141 (149) | 130 | 149 | 5 |
| Config completa | 1.25 | bloodshell | 32,3 (32,3) | 32,2 | 32,3 | 5 |
| Config completa | 1.25 | Quickshell OpenGL | 326 (333) | 314 | 333 | 5 |
| Config completa | 1.25 | Quickshell Vulkan | 293 (298) | 277 | 298 | 5 |

## Barra mínima

Mediana y, entre paréntesis, p95 de las corridas.

| Escala | Escenario | Programa | CPU % | CPU del compositor % | Despertares/s | PSS MB | Privada MB |
| --- | --- | --- | --- | --- | --- | --- | --- |
| 1.25 | Reposo | bloodshell | 0,00 (0,00) | 0,00 (0,00) | 0,00 (0,00) | 9,19 (9,19) | 8,68 (8,68) |
| 1.25 | Reposo | Piso en C | 0,00 (0,00) | 0,00 (0,00) | 0,00 (0,00) | 5,53 (5,53) | 5,03 (5,03) |
| 1.25 | Reposo | Quickshell OpenGL | 0,00 (0,00) | 0,00 (0,00) | 0,00 (0,00) | 165 (165) | 160 (160) |
| 1.25 | Reposo | Quickshell Vulkan | 0,00 (0,00) | 0,00 (0,00) | 0,00 (0,00) | 133 (133) | 128 (128) |
| 1.25 | 10 cambios por segundo | bloodshell | 0,60 (0,60) | 0,18 (0,18) | 20,2 (20,2) | 10,2 (10,2) | 9,52 (9,52) |
| 1.25 | 10 cambios por segundo | Piso en C | 0,29 (0,29) | 0,19 (0,19) | 20,2 (20,2) | 5,76 (5,76) | 5,09 (5,09) |
| 1.25 | 10 cambios por segundo | Quickshell OpenGL | 3,00 (3,00) | 0,26 (0,26) | 233 (233) | 161 (161) | 156 (156) |
| 1.25 | 10 cambios por segundo | Quickshell Vulkan | 3,57 (3,57) | 0,26 (0,26) | 364 (364) | 134 (134) | 129 (129) |
| 1.25 | 60 cambios por segundo | bloodshell | 3,35 (3,35) | 0,99 (0,99) | 121 (121) | 11,3 (11,3) | 10,7 (10,7) |
| 1.25 | 60 cambios por segundo | Piso en C | 2,08 (2,08) | 1,42 (1,42) | 181 (181) | 5,75 (5,75) | 5,09 (5,09) |
| 1.25 | 60 cambios por segundo | Quickshell OpenGL | 19,8 (19,8) | 1,56 (1,56) | 1 318 (1 318) | 160 (160) | 155 (155) |
| 1.25 | 60 cambios por segundo | Quickshell Vulkan | 23,1 (23,1) | 1,49 (1,49) | 2 126 (2 126) | 135 (135) | 130 (130) |

## Config completa

Mediana y, entre paréntesis, p95 de las corridas.

| Escala | Escenario | Programa | CPU % | CPU del compositor % | Despertares/s | PSS MB | Privada MB |
| --- | --- | --- | --- | --- | --- | --- | --- |
| 1.25 | Reposo | bloodshell | 0,03 (0,03) | 0,00 (0,00) | 1,00 (1,00) | 12,6 (12,6) | 11,5 (11,5) |
| 1.25 | Reposo | Quickshell OpenGL | 0,82 (0,82) | 0,08 (0,08) | 60,9 (60,9) | 199 (199) | 190 (190) |
| 1.25 | Reposo | Quickshell Vulkan | 1,16 (1,16) | 0,11 (0,11) | 105 (105) | 183 (183) | 174 (174) |
| 1.25 | 10 cambios por segundo | bloodshell | 1,92 (1,92) | 0,99 (0,99) | 138 (138) | 13,3 (13,3) | 12,3 (12,3) |
| 1.25 | 10 cambios por segundo | Quickshell OpenGL | 15,1 (15,1) | 1,78 (1,78) | 1 252 (1 252) | 201 (201) | 192 (192) |
| 1.25 | 10 cambios por segundo | Quickshell Vulkan | 22,3 (22,3) | 2,21 (2,21) | 2 190 (2 190) | 183 (183) | 174 (174) |
| 1.25 | 60 cambios por segundo | bloodshell | 5,81 (5,81) | 0,97 (0,97) | 188 (188) | 13,5 (13,5) | 12,4 (12,4) |
| 1.25 | 60 cambios por segundo | Quickshell OpenGL | 17,7 (17,7) | 1,66 (1,66) | 1 391 (1 391) | 201 (201) | 192 (192) |
| 1.25 | 60 cambios por segundo | Quickshell Vulkan | 27,6 (27,6) | 2,26 (2,26) | 2 333 (2 333) | 184 (184) | 175 (175) |
| 1.25 | Música | bloodshell | 0,22 (0,22) | 0,03 (0,03) | 17,5 (17,5) | 13,5 (13,5) | 12,5 (12,5) |
| 1.25 | Música | Quickshell OpenGL | 13,7 (13,7) | 1,83 (1,83) | 1 229 (1 229) | 200 (200) | 192 (192) |
| 1.25 | Música | Quickshell Vulkan | 19,9 (19,9) | 2,11 (2,11) | 2 194 (2 194) | 184 (184) | 175 (175) |
| 1.25 | 20 avisos seguidos | bloodshell | 2,52 (2,52) | 1,33 (1,33) | 86,3 (86,3) | 20,3 (20,3) | 19,1 (19,1) |
| 1.25 | 20 avisos seguidos | Quickshell OpenGL | 19,7 (19,7) | 2,82 (2,82) | 871 (871) | 224 (224) | 216 (216) |
| 1.25 | 20 avisos seguidos | Quickshell Vulkan | 23,5 (23,5) | 3,14 (3,14) | 1 299 (1 299) | 209 (209) | 200 (200) |

## Abrir un menú

Desde el clic, o desde que se lanza el comando del atajo, hasta que cambia la pantalla. Mediana y p95.

![Tiempo para abrir cada menú](benchmarks/menus-1.25.svg)

| Escala | Menú | Con | bloodshell ms | Quickshell OpenGL ms | Quickshell Vulkan ms |
| --- | --- | --- | --- | --- | --- |
| 1.25 | centro de control | clic | 17,3 (17,4) | 83,1 (83,6) | 67,0 (67,2) |
| 1.25 | centro de control | atajo | 17,1 (17,3) | 114 (120) | 97,3 (99,0) |
| 1.25 | avisos | clic | 16,4 (16,5) | 49,0 (49,1) | 32,8 (32,9) |
| 1.25 | avisos | atajo | 16,4 (16,4) | 97,5 (97,6) | 81,7 (81,9) |
| 1.25 | apagar | clic | 17,4 (17,4) | 48,8 (48,8) | 32,8 (32,9) |
| 1.25 | apagar | atajo | 17,4 (17,6) | 97,3 (97,3) | 81,8 (82,0) |
| 1.25 | calculadora | atajo | 17,5 (17,7) | 98,0 (98,0) | 81,9 (82,0) |
| 1.25 | portapapeles | atajo | 17,5 (17,6) | 106 (114) | 81,7 (81,8) |
| 1.25 | red | clic | 18,0 (18,2) | 65,6 (65,7) | 33,3 (33,3) |
| 1.25 | red | atajo | 17,9 (17,9) | 97,7 (97,9) | 81,8 (81,8) |
| 1.25 | sonido | clic | 17,1 (17,1) | 65,6 (65,6) | 41,5 (49,7) |
| 1.25 | sonido | atajo | 17,0 (17,1) | 97,7 (97,8) | 81,9 (82,0) |
| 1.25 | bluetooth | clic | 16,7 (16,7) | 65,3 (65,4) | 32,9 (33,0) |
| 1.25 | bluetooth | atajo | 16,7 (16,7) | 97,6 (97,6) | 81,5 (81,7) |
| 1.25 | energía | clic | 17,5 (17,5) | 66,1 (66,1) | 50,0 (50,1) |
| 1.25 | energía | atajo | 17,6 (17,6) | 98,3 (98,3) | 82,7 (82,7) |
| 1.25 | sistema | atajo | 17,1 (17,2) | 99,1 (101) | 82,6 (82,7) |
| 1.25 | música | clic | 16,6 (16,7) | 65,2 (65,3) | 41,1 (49,2) |
| 1.25 | música | atajo | 16,5 (16,5) | 97,4 (97,5) | 81,5 (81,5) |
| 1.25 | calendario | clic | 16,6 (16,6) | 57,4 (65,4) | 41,5 (49,5) |
| 1.25 | calendario | atajo | 16,6 (16,6) | 98,1 (98,2) | 81,7 (81,7) |
| 1.25 | **todos** | clic | 17,1 (18,2) | 65,4 (83,6) | 33,3 (67,2) |
| 1.25 | **todos** | atajo | 17,1 (17,9) | 97,7 (114) | 81,8 (95,6) |

## Píxeles repintados

Lo que cada uno le declara al compositor, con la config completa.

| Escala | Escenario | Programa | Cuadros/s | Píxeles/s | Píxeles por cuadro |
| --- | --- | --- | --- | --- | --- |
| 1.25 | Reposo | bloodshell | 0,00 | 0 | — |
| 1.25 | Reposo | Quickshell OpenGL | 4,83 | 352 640 | 72 960 |
| 1.25 | Reposo | Quickshell Vulkan | 3,67 | 267 520 | 72 960 |
| 1.25 | 10 cambios por segundo | bloodshell | 62,0 | 164 784 | 2 658 |
| 1.25 | 10 cambios por segundo | Quickshell OpenGL | 62,0 | 4 523 520 | 72 960 |
| 1.25 | 10 cambios por segundo | Quickshell Vulkan | 61,7 | 4 499 200 | 72 960 |
| 1.25 | Música | bloodshell | 2,00 | 5 973 | 2 987 |
| 1.25 | Música | Quickshell OpenGL | 62,0 | 4 523 520 | 72 960 |
| 1.25 | Música | Quickshell Vulkan | 61,7 | 4 499 200 | 72 960 |

## Uso largo

Cambios de escritorio, avisos, música y los 12 menús en vueltas seguidas. PSS / privada, en MB.

![Memoria durante el uso largo](benchmarks/largo.svg)

| Programa | Minutos | Al empezar | Minuto 1 | A la mitad | Al final | Descriptores | Vueltas |
| --- | --- | --- | --- | --- | --- | --- | --- |
| bloodshell | 2 | 11,3 / 10,0 | 18,8 / 17,4 | 18,8 / 17,4 | 19,6 / 18,2 | 21 → 21 | 11 |
| Quickshell OpenGL | 2 | 217 / 211 | 276 / 270 | 276 / 270 | 292 / 283 | 46 → 46 | 10 |

<!-- /datos -->
