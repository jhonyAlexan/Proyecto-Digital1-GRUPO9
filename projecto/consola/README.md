# Consola completa

Es el SoC de la consola con todos los periféricos de los grupos conectados al procesador, listo para la Tang Nano 9K. Cada periférico se toma de la carpeta de su grupo (el `Makefile` los lista), así que si un grupo corrige su Verilog, la consola usa la versión nueva sin copiar nada.

| Dirección | Periférico | Grupo | Archivos |
|---|---|---|---|
| `0x0040` | UART del PC (y LED 5) | curso | `rtl/uart/` |
| `0x0041` | GPIO: botón S2 y LEDs | curso | `rtl/perip_gpio.v` |
| `0x0042` | Multiplicador | curso | `rtl/mult/` |
| `0x0043` | Audio I2S al MAX98357A | G5 | `Grupos/G5/audio/rtl/` |
| `0x0044` | Pantalla HUB75 64 × 64 | G4 | `Grupos/G4/rtl/` |
| `0x0045` | Flash SPI | G2 | `Grupos/G2/rtl/` |
| `0x0047` | Mandos (UART desde la ESP32 de la consola) | G1 | `Grupos/G1/mandos/rtl/` |
| el resto | RAM de 32 KB con el programa | curso | `rtl/memory/` |

Los registros de cada periférico están en el encabezado de `rtl/SOC.v` y en el README de cada grupo.

## Cómo cargar un programa

Desde `projecto/consola`, con el entorno del curso. El programa que va en la RAM se elige con `HEX` (un `.hex` ya compilado) o con `PROG` (un `.c` de `firmware/`).

```
# El juego (G6)
make -C ../../Grupos/G6/firmware
make syn BOARD=tangnano9k HEX=../../Grupos/G6/firmware/firmware.hex
make config BOARD=tangnano9k

# Las pruebas de entradas y salidas (G6)
make -C ../../Grupos/G6/pruebas
make syn BOARD=tangnano9k HEX=../../Grupos/G6/pruebas/pruebas.hex
make config BOARD=tangnano9k

# El diagnóstico de la consola: escribe por la UART qué responde
make syn BOARD=tangnano9k PROG=consola
make config BOARD=tangnano9k
make terminal BOARD=tangnano9k
```

`make syn` tarda unos 2 minutos. `make config` se borra al apagar; `make config-flash BOARD=tangnano9k` lo deja guardado.

`firmware/consola.c` (el diagnóstico) prueba cada periférico y escribe el resultado por la UART del PC:

- **MULT:** calcula 7 × 6.
- **AUDIO:** un pitido de 440 Hz durante 0,2 s.
- **PANTALLA:** 8 barras de colores con marco blanco, y si `FRAME` avanza.
- **FLASH:** los primeros 8 bytes de la flash. Solo lee (comando `0x03`): no borra ni escribe nada.
- **MANDOS:** `STATUS`, `JOY1` y `JOY2` cada medio segundo.
- **GPIO:** los LEDs repiten los botones.

## Conexiones

| Señal | Pin | Va a |
|---|---|---|
| Reloj 27 MHz | 52 | (de la tarjeta) |
| Reset | 4 (S1) | (de la tarjeta) |
| Botón | 3 (S2) | (de la tarjeta), `BOTONES[0]` |
| LEDs | 10, 11, 13, 14, 15, 16 | LEDs 0 a 4 = GPIO, LED 5 = UART (bit 2 del control) |
| UART del PC | 17 (TX), 18 (RX) | cable USB |
| Mandos | **28** | TX de la ESP32 de la consola (G1). GND común |
| Audio BCLK, LRC, DIN | 25, 26, 27 | MAX98357A. VIN a 5 V, GND común, GAIN y SD sin conectar |
| HUB75 R1, G1 | 29, 30 | conector del panel |
| HUB75 B1, R2, G2, B2 | **33, 34, 40, 35** | conector del panel |
| HUB75 A, B, C, D | **42, 51, 53, 54** | conector del panel |
| HUB75 E, CLK, LAT, OE | 41, 55, 56, 57 | conector del panel. El panel tiene su propia fuente de 5 V; GND común |
| Flash CS, SCLK, MOSI, MISO | 60, 59, 61, 62 | flash SPI de la tarjeta (G2) |

Hay **dos cambios** respecto a las pruebas de cada grupo, y los dos hay que cablearlos así:

1. **Mandos: del pin 33 al 28.** El G1 usaba el 33, que la pantalla usa para `B1`.
2. **Pantalla: 8 señales salen de los pines 79 a 86.** Esos pines están en el banco 3 de la Tang Nano 9K, el mismo de los botones y los LEDs, que trabaja a 1,8 V. Con ellos, el empaquetado (`gowin_pack`) falla por mezclar 1,8 V y 3,3 V en un banco, y en la placa esas señales saldrían a 1,8 V. Pasan a 29, 30, 33, 34, 35, 40, 41, 42, 51 y 53 a 57, de los bancos 1 y 2 (3,3 V).

Antes de cablear, confirmen cada número con el pinout de la Tang Nano 9K en la wiki de Sipeed.

## Síntesis

Para la Tang Nano 9K (GW1NR-9), con el juego del G6 en la RAM:

| Recurso | Usado | Total | % |
|---|---|---|---|
| LUT4 | 3082 | 8640 | 35 % |
| Flip-flops | 1212 | 6480 | 18 % |
| BSRAM | 18 | 26 | 69 % |
| Pines | 33 | 276 | 11 % |

Frecuencia máxima: 63,3 MHz con los pines del 10 de diciembre; la consola corre a 27 MHz.

## Simulación

`sim/tb_consola.v` es el SoC completo rodeado de modelos de lo que hay afuera de la FPGA:

- **Panel virtual:** reconstruye la imagen desde los pines HUB75 (el del banco del G4).
- **ESP32 de la consola:** envía las tramas de 8 bytes de J1 y J2 por la línea de los mandos.
- **MAX98357A:** decodifica el I2S y mide la frecuencia y la amplitud del tono.
- **Flash:** el modelo del banco del G2.
- **PC:** imprime lo que el programa manda por la UART.

```
# pruebas del G6, con efectos de sonido cortos para que no tarde horas
make -C ../../Grupos/G6/pruebas clean
make -C ../../Grupos/G6/pruebas EXTRA=-DCUADROS_POR_EFECTO=8
make sim-consola HEX=../../Grupos/G6/pruebas/pruebas.hex ARGS=+escenario=pruebas

make -C ../../Grupos/G6/firmware
make sim-consola HEX=../../Grupos/G6/firmware/firmware.hex ARGS=+escenario=juego

make sim-consola PROG=consola ARGS=+escenario=consola

python3 sim/panel_png.py build/*.txt      # imágenes del panel en build/*.png
```

Cada simulación tarda entre 5 y 15 minutos. Al final compara lo que salió con lo esperado y escribe `RESULTADO: PASA (n comprobaciones)` o `RESULTADO: FALLA (k de n)`, con una línea `OK` o `FALLA` por cada comprobación:

| Escenario | Qué compara |
|---|---|
| `pruebas` (15) | Marco, barras y esquinas del panel; `STATUS` = `0011`; J1 y J2 conectados; posición de los dos puntos; botón, golpe, botón 3 de la consola y su LED; sin errores; 880, 220 y 110 Hz medidos en el I2S a menos del 2 %, con amplitud 64 y rampa hasta 16 |
| `juego` (6) | Menú con PELEA marcada; J1 y J2 en rojo sin tramas y en verde con tramas; 880 Hz al elegir la pelea; 3 vidas de cada uno en el marcador; el robot y el caballero en la isla. El Tron se prueba en la simulación del G6 (`Grupos/G6/pruebas/simulacion`), que es más rápida |
| `consola` (9) | 7 × 6 = 42; 440 Hz medido; barras y marco; `FRAME` avanza; los 8 bytes de la flash; `STATUS` y J1 de los mandos; LED del GPIO |

Antes de volver a cargar el juego o las pruebas en la placa, se recompilan sin `EXTRA` (`make -C ../../Grupos/G6/pruebas clean` y `make -C ../../Grupos/G6/pruebas`).

Resultados (estas imágenes salen de los pines del panel virtual; están en `sim/resultados/`):

| Programa | Qué se comprobó |
|---|---|
| Pruebas del G6 | Prueba 1: marco, 7 colores y esquinas. Prueba 2: J1 con X = 100, Y = 100 y botón; J2 con X = −100 y golpe; el botón 3 de la consola; `STATUS` = `0011` y sin errores. Prueba 3: el I2S mide 881, 221 y 110 Hz (se esperan 879, 220 y 110), con amplitud 64 que baja a 32 y 16 al apagar |
| Juego del G6 | Arranca en el menú (PELEA o TRON) con J1 y J2 en rojo y, cuando llegan las tramas, en verde. El botón de J1 elige la pelea y suena el tono de 881 Hz. Los dos corren el uno hacia el otro |
| Diagnóstico | 7 × 6 = 42, pitido de 440 Hz medido en el I2S, barras en el panel con `FRAME` avanzando, los 8 bytes del modelo de la flash y los mandos con `STATUS` = 3 y J1 en X = 10, Y = −10 con el botón oprimido |

| Prueba 1 | Prueba 2 | Prueba 3 | Juego: menú | Juego: pelea |
|---|---|---|---|---|
| ![](sim/resultados/pruebas_1_pantalla.png) | ![](sim/resultados/pruebas_2_entradas.png) | ![](sim/resultados/pruebas_3_sonido.png) | ![](sim/resultados/juego_2_menu_con_mandos.png) | ![](sim/resultados/juego_3_pelea.png) |

La simulación del curso (`make sim` con `hola.c`) sigue dando lo mismo, y la Colorlight sigue sintetizando.

## Orden para probar en la placa

1. **Diagnóstico** (`PROG=consola` y `make terminal`). Sin nada conectado debe salir el texto con `MULT 7 x 6 = 42`, y el LED 0 debe prenderse mientras se oprime S2.
2. **Pantalla:** conectar el panel. Con el diagnóstico salen las barras y `FRAME` avanza.
3. **Audio:** conectar el MAX98357A. Con el diagnóstico suena el pitido al arrancar (S1 lo repite).
4. **Mandos:** conectar la ESP32 de la consola al pin 28 y encender los mandos. `STATUS` debe quedar en `...3` y `JOY1`/`JOY2` deben cambiar al moverlos.
5. **Flash:** en el diagnóstico salen los 8 primeros bytes de la flash, y no `sin respuesta`.
6. **Pruebas del G6** (`HEX=.../pruebas.hex`): llenar la tabla de `Grupos/G6/pruebas/README.md`.
7. **Juego** (`HEX=.../firmware.hex`).

Si un paso falla, los siguientes se pueden probar igual: cada periférico es independiente.
