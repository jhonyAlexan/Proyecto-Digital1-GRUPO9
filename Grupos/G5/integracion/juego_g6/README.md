# Parche del juego para la prueba con un solo mando

Este parche cambia dos cosas del firmware del juego de la consola (`Grupos/G6/firmware`). Se usó en el archivo de la consola que se cargó para la prueba y la presentación del 15 de diciembre de 2026. **No modifica la carpeta del G6:** queda aquí como parche, para que ese grupo decida si lo integra.

## Qué cambia

| Archivo | Antes | Con el parche |
|---|---|---|
| `menu.c` y `juego.c` | El juego solo arranca si los dos mandos están conectados | Arranca con uno o con los dos mandos conectados |
| `menu.c` | Para volver al menú había que reiniciar la consola | Se vuelve al menú manteniendo 2 s el botón S2 de la consola, o en un mando el botón y el ataque a la vez (en la PCB del G5: B y A) |

## Por qué

- En la prueba del 15 de diciembre solo funcionó el mando del jugador 1. Sin el parche, el juego se quedaba en la pantalla de inicio esperando al segundo mando.
- La consola quedó alimentada todo el tiempo con 5 V, así que reiniciarla para volver al menú no era práctico.

## Cómo usarlo

Desde la raíz del repositorio:

```bash
git apply Grupos/G5/integracion/juego_g6/juego_g6.patch      # aplicar
git apply -R Grupos/G5/integracion/juego_g6/juego_g6.patch   # quitar
```

Después se compila la consola como siempre.

## Comprobado

- El parche aplica sin conflictos sobre `main` del 15 de diciembre de 2026 (commit `65c6c89`).
- El firmware compila con el parche: `firmware.bin` pasa de 11 680 a 11 908 bytes.
- En la consola de la presentación: el juego arrancó con el mando del jugador 1.
