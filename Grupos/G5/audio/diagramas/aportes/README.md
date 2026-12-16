# Figuras de Andrés González

Andrés González hizo estas dos figuras para el README del audio en noviembre de 2026. El 23 de noviembre, al rehacer la etapa de diseño con figuras nuevas, se reemplazaron por las figuras 3 y 5 actuales y salieron del repositorio (commit `5f852be`). Aquí vuelven, sin cambios, con su crédito.

| Archivo | Qué muestra | Commit original | La versión actual |
|---|---|---|---|
| [`caja_negra.png`](caja_negra.png) | Caja negra de `peripheral_audio`: entradas del bus (HCLK, Reset, cs, wr, addr, d_in) y salidas hacia el MAX98357A y el bus | `b992b32` (17 de noviembre) | Figura 5 del README |
| [`fig1_trama_i2s.png`](fig1_trama_i2s.png) | Trama I2S completa con el reloj de 25 MHz: 32 BCLK, 1024 ciclos, 40,96 µs | `e76eb0e` (13 de noviembre) | Figura 3 del README |

La figura 4 del README actual (detalle del cambio de LRCLK) también es de Andrés: la subió el 13 de noviembre y sigue en uso, solo con otro número. Andrés además hizo el marco teórico inicial, la revisión contra la hoja de datos del MAX98357A, el diagrama del montaje (figura 13), el video y la redacción de la etapa de implementación, y la documentación y la prueba en el PC del driver `audio.h`.
