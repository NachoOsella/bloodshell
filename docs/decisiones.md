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
