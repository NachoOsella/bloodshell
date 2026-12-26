# Estado

| Fase | Estado |
| --- | --- |
| 0. Base y prueba de rendimiento | cerrada a escala 1.25; falta repetirla a escala 1 |
| 1. Runtime | en curso |
| 2 a 8 | pendientes |

## Fase 0: barra mínima

25 elementos, 1920x1200 a 1.25. Mediana de 20 arranques y 5 corridas de cada otro escenario, alternando el orden.

| Medida | Meta | bloodshell | Quickshell OpenGL | Quickshell Vulkan | Resultado |
| --- | --- | --- | --- | --- | --- |
| PSS en reposo | 8 veces menos | 4,8 MB | 176,8 MB | 137,8 MB | 28 veces menos que el mejor |
| Arranque hasta ver la barra | 4 veces menos | 25 ms | 211 ms | 174 ms | 7,0 veces menos |
| CPU con 10 cambios por segundo | 4 veces menos | 0,47 % | 3,17 % | 3,69 % | 6,7 veces menos |
| CPU en reposo | menos de 0,1 % | 0,00 % | 0,00 % | 0,00 % | cumple |

Los datos crudos están en `bench/results/fase0-125.jsonl`.

Límites de esta medición:

- Se hizo en un contenedor sin GPU, con Sway sin pantalla. Quickshell dibuja por software, que es su peor caso. Falta repetirla en la Intel Arc con Hyprland, donde la diferencia de CPU puede ser menor.
- Quickshell es 0.3.2, pero de Nixpkgs y no del paquete de Arch: los servidores de Arch no se alcanzan desde el contenedor.
- El reposo se midió 20 s por corrida, no 60 s. La medición final usa 60 s.
