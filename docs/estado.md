# Estado

| Fase | Estado |
| --- | --- |
| 0. Base y prueba de rendimiento | cerrada, a escala 1 y 1.25 |
| 1. Runtime | cerrada |
| 2 a 5 | en curso |
| 6 a 8 | pendientes |

## Fase 0: barra mínima

25 elementos, 1920x1200 a 1.25. Mediana de 20 arranques y 5 corridas de cada otro escenario, alternando el orden.

| Medida | Meta | bloodshell | Quickshell OpenGL | Quickshell Vulkan | Resultado |
| --- | --- | --- | --- | --- | --- |
| PSS en reposo | 8 veces menos | 4,8 MB | 176,8 MB | 137,8 MB | 28 veces menos que el mejor |
| Arranque hasta ver la barra | 4 veces menos | 25 ms | 211 ms | 174 ms | 7,0 veces menos |
| CPU con 10 cambios por segundo | 4 veces menos | 0,47 % | 3,17 % | 3,69 % | 6,7 veces menos |
| CPU en reposo | menos de 0,1 % | 0,00 % | 0,00 % | 0,00 % | cumple |

A escala 1, ya con el runtime de la fase 1 (6 arranques y 2 corridas de 6 a 8 s: medida rápida):

| Medida | bloodshell | Mejor Quickshell | Veces menos |
| --- | --- | --- | --- |
| PSS en reposo | 6,2 MB | 137,8 MB | 22 |
| Arranque | 18,9 ms | 134,7 ms | 7,1 |
| CPU con 10 cambios por segundo | 0,54 % | 2,84 % | 5,3 |
| CPU en reposo | 0,00 % | 0,00 % | cumple |

Los datos crudos están en `bench/results/fase0-125.jsonl` y `bench/results/fase1-1.jsonl`.

Límites de esta medición:

- Se hizo en un contenedor sin GPU, con Sway sin pantalla. Quickshell dibuja por software, que es su peor caso. Falta repetirla en la Intel Arc con Hyprland, donde la diferencia de CPU puede ser menor.
- Quickshell es 0.3.2, pero de Nixpkgs y no del paquete de Arch: los servidores de Arch no se alcanzan desde el contenedor.
- El reposo se midió 20 s por corrida, no 60 s. La medición final usa 60 s.

## Fase 1: runtime

Probado con `engine/lua/runtime_tests.blood` y a mano en Sway sin pantalla:

- Cambiar un dato reejecuta solo el componente que lo lee. Con 100 cambios, `stats` muestra la vista de la barra ejecutada 1 vez y el componente 100.
- Un bucle infinito o un error en una vista deja andando a las demás, y la vista se recupera sola cuando cambia lo que leyó.
- Un servicio arranca cuando alguien lo lee y se detiene cuando nadie lo usa.
- Al guardar se recarga. Si la config nueva falla sigue la anterior, con archivo y línea en pantalla.
- `run`, `check`, `ipc call`, `inspect`, `stats` y `reload`.
