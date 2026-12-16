# Mando completo: joystick, IMU y empaquetador

> **Estado:** Probado en la PCB v1 el 15 de diciembre de 2026 (sección 8.3): palanca, botones A y B, golpe, LED de la tapa, batería y llegada a la consola. En la presentación se jugó con el mando del jugador 1; el del jugador 2 no llegó a la pantalla. El testbench pasa (485 comprobaciones, también con las opciones de la sección 8.5) y la síntesis también, en la PCB v1 y en protoboard, como jugador 1 y como jugador 2. Falta la prueba de los dos mandos al tiempo con la consola.

## 1. Qué hay en esta carpeta

Aquí se junta en una sola FPGA todo lo que va dentro de un mando: el joystick, la IMU y el empaquetador que arma la trama para la consola. La ESP32-C3 del mando hace dos trabajos: lee el joystick con su ADC y reenvía las tramas a la consola por ESP-NOW.

| Bloque | Archivo | Origen | Cambios |
|---|---|---|---|
| Unión del mando | [`rtl/mando.v`](rtl/mando.v) | G5 | Nuevo; opciones de ejes invertidos y sin click (sección 8.5) |
| Cuándo sale la trama | [`rtl/ventana_tramas.v`](rtl/ventana_tramas.v) | G5 | Nuevo |
| Joystick | [`../joystick/rtl/`](../joystick/rtl/) | G5 | Ninguno: se usa desde su carpeta |
| IMU lista para integrar | [`rtl/imu_golpe.v`](rtl/imu_golpe.v) | G5, a partir del `top.v` del G3 | Sin la UART hacia el PC ni los LEDs, con los tiempos como parámetros |
| Maestro SPI y detector de golpe | [`rtl/g3/`](rtl/g3/) | Copia del G3 | Ninguno |
| Empaquetador y UART | [`rtl/g1/`](rtl/g1/) | Copia del G1 | Una entrada `disparo` en el empaquetador, marcada «Cambio del G5» |
| Prueba en la Tang Nano 9K (protoboard) | [`rtl/placas/tangnano9k/`](rtl/placas/tangnano9k/) | G5 | Nuevo |
| Mando en la PCB v1 | [`rtl/placas/pcb_v1/`](rtl/placas/pcb_v1/) | G5 | Nuevo: botones A y B con antirrebote y LED de la tapa (sección 8) |
| Programa de la ESP32-C3 | [`esp32c3/mando_c3/mando_c3.ino`](esp32c3/mando_c3/mando_c3.ino) | Copia del G1 | Radio a 8,5 dBm y temperatura en la línea de estado, marcados «Cambio del G5»; opción `USAR_CLICK` (sección 8.5) |
| Programa para una ESP32 normal | [`esp32/mando_esp32_sin_radio/`](esp32/mando_esp32_sin_radio/mando_esp32_sin_radio.ino) | G5, a partir del programa del G1 | Pines de la ESP32 normal y radio apagada; solo para probar la FPGA (plan B de la sección 7) |
| Respaldo con ESP32 DevKit | [`esp32/mando_esp32_devkit/`](esp32/mando_esp32_devkit/mando_esp32_devkit.ino) | G5, a partir del programa de la C3 | Pines de la DevKit y la UART2, con la radio; sin comprobar (sección 8.6) |
| Carga desde la terminal | [`scripts/`](scripts/) | G5 | `cargar_c3.sh` y `monitor.sh` para la C3 y la Tang; `esp32.sh` para la DevKit (sección 8.6) |

Cada copia dice en su primera línea de qué archivo y de qué commit sale. Las copias evitan que un cambio en otra carpeta rompa el mando sin que nadie lo note.

## 2. Cómo funciona

Cada 10 ms la FPGA le pide la lectura a la ESP32-C3 con `?`. La ESP32-C3 responde con el paquete del joystick, y la FPGA lo valida y guarda X, Y y el botón. Al mismo tiempo, la IMU lee el BMI160 por SPI unas 100 veces por segundo y pone `golpe` en 1 durante 150 ms cuando detecta un golpe.

Cinco milisegundos después de cada `?`, el empaquetador arma la trama con X, Y, botón y golpe y la envía por el mismo cable a la ESP32-C3, que la reenvía a la consola. Por eso el mando envía 100 tramas por segundo.

| Byte | 0 | 1 | 2 | 3 | 4 | 5 | 6 | 7 |
|---|---|---|---|---|---|---|---|---|
| Contenido | `0xAA` | jugador | secuencia | X | Y | botón (bit 0) | golpe (bit 0) | XOR de 1 a 6 |

Una trama de 8 bytes de 10 bits a 115 200 baudios tarda:

```math
T_{trama} = \frac{8 \cdot 10}{115\,200} \approx 0{,}69\ \mathrm{ms}
```

Sale a los 5 ms y termina a los 5,7 ms; el siguiente `?` llega a los 10 ms. Nunca se tocan.

## 3. Qué se corrigió al unir

1. **Un solo cable para dos cosas.** La solicitud `?` y las tramas salen por el mismo cable hacia la ESP32-C3. Si se cruzan, los bytes se mezclan. `ventana_tramas.v` mira la línea de la solicitud y deja salir la trama 5 ms después de cada `?`; las dos líneas se unen con un AND, porque las dos reposan en 1.
2. **El empaquetador enviaba por su cuenta.** Enviaba cada 1/30 s con su propio contador, y tarde o temprano caía encima de un `?`. Ahora sale con la entrada `disparo` (parámetro `USAR_DISPARO = 1`); con `USAR_DISPARO = 0` funciona igual que antes.
3. **La IMU estaba dentro de una prueba.** Su lógica vivía en el `top.v` de la prueba, junto con la UART hacia el PC y los LEDs. `imu_golpe.v` deja solo la configuración, la lectura y el detector.
4. **Pines.** El pin 28 pasa a ser el CS del BMI160, así que la entrada de la UART pasa del 28 al 30. La salida sigue en el 29.
5. **Reset.** El joystick usa `rst` (1 = reset) y los módulos copiados usan `rst_n` (0 = reset); `mando.v` hace la conversión.

## 4. Pines

| Señal | Tang Nano 9K | Va a |
|---|---|---|
| Solicitud y tramas | 29 (sale) | GPIO20 de la ESP32-C3 (RX) |
| Paquete del joystick | 30 (entra) | GPIO21 de la ESP32-C3 (TX) |
| SCLK | 25 | SCL del módulo BMI160 |
| MOSI | 26 | SDA del módulo BMI160 |
| MISO | 27 | SAO del módulo BMI160 |
| CS | 28 | CS del módulo BMI160 |
| 3,3 V y GND | 3V3 y GND | VIN y GND del módulo BMI160 (nunca 5 V) |
| S1 | 4 | Reset |
| S2 | 3 | Golpe de prueba: sirve aunque la IMU no esté conectada |

| Señal | ESP32-C3 | Va a |
|---|---|---|
| Eje X | GPIO0 | VRx del joystick |
| Eje Y | GPIO1 | VRy del joystick |
| Botón | GPIO10 | SW del joystick |
| Alimentación del joystick | 3V3 y GND | + y GND del joystick |

Los pines 25 a 30 son del banco 2, de 3,3 V, igual que la ESP32-C3 y el BMI160. Del módulo BMI160 solo se conectan los 4 hilos del SPI, la alimentación y GND; INT1 e INT2 quedan libres y no hacen falta resistencias. Las dos placas y el sensor comparten GND.

**LEDs de la Tang Nano 9K** (encendido = 1):

| LED | Significa |
|---|---|
| 0 | Comunicación con la ESP32-C3 funcionando |
| 1 | Golpe (de la IMU o de S2) |
| 2 | Botón del joystick presionado |
| 3 | Cambia cada 50 tramas: si las tramas salen, se prende y se apaga una vez por segundo |
| 4 | X > +32 (derecha) |
| 5 | X < −32 (izquierda) |

## 5. Simulación

```bash
cd rtl
make
```

El testbench [`tb_mando.v`](rtl/tb_mando.v) tiene un modelo de la ESP32-C3, que responde cada `?` y revisa cada trama, y un modelo del BMI160 por SPI. Para que sea corta, la solicitud sale cada 2 ms y la trama 1 ms después. El guion es este:

| Momento | Qué pasa | Qué se comprueba |
|---|---|---|
| 0 a 7 ms | X = +70, Y = −10 | Cada trama lleva lo último que llegó, con jugador, secuencia y XOR correctos |
| 7 ms | X = −127, Y = +127, botón | Las tramas cambian |
| 11 ms | Golpe en la IMU durante 1 ms | El golpe llega en las tramas |
| 15 ms | Golpe con S2 durante 3 ms | También llega |
| 19 ms | La ESP32-C3 deja de responder | Las tramas siguen con los últimos valores y `comunicacion_ok` cae a 0 |
| 43 ms | Vuelve a responder | La comunicación vuelve y llegan los valores nuevos |
| 50 ms | Botón B de la PCB (`boton_prueba`) durante 3 ms | Sale en las tramas aunque la C3 diga que el botón está suelto |
| Todo el tiempo | | La solicitud y la trama nunca salen a la vez |

Resultado:

```text
IMU: 1642 lecturas de registros. Golpes en tramas: 1 por la IMU, 2 por S2.
Tramas: 3 con X = +70, 18 con X = -127, 4 con X = +10, 1 con el botón B; 11 sin respuesta de la C3.
27 solicitudes, 15 respuestas, 26 tramas, 485 comprobaciones bien, 0 fallan == PASA
```

Para comprobar que el testbench detecta errores, se probó con la trama casi encima del `?` (retardo de 100 ciclos): da NO PASA y marca que la solicitud y la trama salen a la vez.

## 6. Síntesis

```bash
cd rtl
make syn                       # PCB v1, jugador 1: build/pcb/j1/mando.fs
make syn JUGADOR=2             # PCB v1, jugador 2: build/pcb/j2/mando.fs
make syn PLACA=protoboard      # montaje en protoboard: build/protoboard/j1/mando.fs
make recursos
```

`JUGADOR` cambia el parámetro del mismo nombre en el top de la placa sin editar el archivo, y `PLACA` elige los pines (`pcb`, el valor por defecto, o `protoboard`). Cada placa y cada jugador tienen su carpeta en `build/`, así que no se mezclan. Ese número viaja en el byte 1 de cada trama y es el que usa la consola para saber de quién es. Cualquier otro valor se rechaza.

| Recurso | Usado (jugador 1) |
|---|---|
| IOB | 15 de 276 |
| LUT4 | 1414 de 8640 (16 %) |
| ALU | 488 de 6480 |
| DFF | 516 de 6480 |
| Frecuencia máxima | 44,65 MHz el jugador 1 y 42,15 MHz el jugador 2 (el reloj es de 27 MHz) |

En la PCB v1 (jugador 1, con el umbral de 8.4): 18 IOB, 1510 LUT4 (17 %), 554 ALU y 584 DFF; frecuencia máxima de 42,05 MHz (el reloj es de 27 MHz).

## 7. Prueba en la placa

La prueba tiene cuatro partes y se hace en orden: preparar las placas (7.1), probar con los cables USB y el monitor serie (7.2), probar con la batería (7.3) y guardar la evidencia (7.4). La tabla 7.5 dice qué hacer si algo falla.

### 7.1 Preparación

| Paso | Qué se hace | Por qué |
|---|---|---|
| 1 | Con la Tang Nano 9K por USB: `cd rtl` y `make config-flash` (para el jugador 2: `make config-flash JUGADOR=2`) | Deja el diseño guardado en la flash de la tarjeta. Con `make config` se borra al quitar el cable, y con la batería no habría diseño |
| 2 | En el IDE de Arduino abrir [`mando_c3.ino`](esp32c3/mando_c3/mando_c3.ino), con la placa «ESP32C3 Dev Module» y **«USB CDC On Boot: Enabled»**. `JUGADOR` en 1 (o 2) y `SIN_FPGA` en `false` | Con «Disabled» el monitor serie no muestra nada y el texto sale por GPIO21, el mismo cable que va a la FPGA. El IDE lo vuelve a poner en «Disabled» cada vez que se cambia de placa: revisarlo antes de cada carga |
| 3 | Cargar el programa **sin tocar la palanca** | Al arrancar mide el centro de los ejes |
| 4 | Desconectar todo y cablear la sección 4: UART (29 → GPIO20, 30 ← GPIO21), BMI160 (25 a 28 y 3V3), joystick (GPIO0, GPIO1, GPIO10 y 3V3) y GND común | Cablear con todo apagado evita cortos mientras se mueven los cables |

Si la carga de la ESP32-C3 falla con «No serial data received», se mantiene oprimido BOOT, se oprime y suelta RST, y se suelta BOOT: la C3 entra en modo de carga. En Linux, `ls -l /dev/serial/by-id/` muestra qué puerto es cada placa: «Espressif» es la C3 y «SIPEED» la Tang Nano.

**Plan B:** si la ESP32-C3 no funciona o se calienta demasiado, sirve una ESP32 normal con [`mando_esp32_sin_radio.ino`](esp32/mando_esp32_sin_radio/mando_esp32_sin_radio.ino) (placa «ESP32 Dev Module»). Su UART usa GPIO16 (desde el pin 29) y GPIO17 (hacia el pin 30), y el joystick va a GPIO34, GPIO35 y GPIO13. La FPGA no cambia. Así se hizo la prueba del 1 de diciembre (7.6).

### 7.2 Prueba con USB

Las dos placas conectadas al PC y el monitor serie de la C3 abierto a 115 200. La C3 escribe una línea cada medio segundo.

| # | Comprobación | Qué debe pasar |
|---|---|---|
| 1 | Arranque | El monitor muestra `G1 mando C3 J1 listo (con FPGA)` y luego una línea de estado cada medio segundo |
| 2 | Temperatura | `temp=` se estabiliza en los primeros 3 minutos por debajo de unos 60 °C. Si pasa de 70 °C, desconectar la C3 (sección 7.5) |
| 3 | Comunicación | LED 0 encendido |
| 4 | Tramas | LED 3 se prende y se apaga una vez por segundo. En cada línea `respuestas` y `reenviadas` suben 50, `descartadas` no sube y `fallos` queda en 0 |
| 5 | Eje X | Palanca a la derecha: `X` llega a 127 y se prende el LED 4. A la izquierda: −127 y LED 5 |
| 6 | Eje Y | Palanca arriba y abajo: `Y` recorre de −127 a 127 |
| 7 | Botón | Al hundir la palanca: LED 2 y `B=1` |
| 8 | Golpe de prueba | Al presionar S2: LED 1 y `A=1` |
| 9 | Golpe con la IMU | Al sacudir el BMI160 con fuerza: LED 1 durante unos 150 ms. En el monitor, `A=1` puede no alcanzar a salir, porque la línea se escribe cada medio segundo: la evidencia es el LED |
| 10 | Falla de la solicitud | Al soltar el cable del pin 29, el LED 0 se apaga en menos de un segundo y el monitor dice `Sin '?' de la FPGA en 1 s`. Al reconectarlo vuelve todo |
| 11 | Falla de la respuesta | Al soltar el cable del pin 30, el LED 0 se apaga. Al reconectarlo se vuelve a prender |
| 12 | Reset | Al oprimir S1, el mando vuelve a funcionar solo en menos de un segundo |

### 7.3 Prueba con batería

Sirve para saber, antes de diseñar la PCB, si el mando funciona con la batería 18650 y el módulo de carga MH-CD42 (chip IP5306). Ese módulo apaga su salida de 5 V si la carga consume menos de 45 mA durante 32 s. Si el mando consume menos, se apagaría solo.

**Antes de conectar:**

- **Desconectar los dos cables USB.** Con un USB conectado, los 5 V del PC y los del módulo quedan unidos. En la PCB eso lo evitan unos diodos; en esta prueba no hay.
- **Revisar dos veces la polaridad de la batería.** Al revés se daña el módulo.
- Tiene que estar hecho el paso 1 de 7.1 (`make config-flash`): sin USB, la Tang Nano solo arranca con lo que tenga en su flash.

| Desde | Hasta |
|---|---|
| Batería 18650 + | BAT del MH-CD42 |
| Batería 18650 − | Un GND del MH-CD42 (los tres GND del módulo están unidos por dentro) |
| OUT-5V del MH-CD42 | El pin marcado 5V en la Tang Nano 9K y el pin 5V de la ESP32-C3 |
| Otro GND del MH-CD42 | GND de la Tang Nano 9K y GND de la ESP32-C3 |

El joystick y el BMI160 quedan como en 7.2: se alimentan del 3V3 de su placa.

| # | Comprobación | Qué debe pasar |
|---|---|---|
| 13 | Encendido | Una pulsación corta de KEY prende los LEDs de nivel del módulo y la salida. Las dos placas arrancan solas: LED 0 encendido y LED 3 parpadeando |
| 14 | No se apaga solo | Durante 2 minutos, más que los 32 s del módulo, LED 0 y LED 3 siguen igual. Si todo se apaga cerca de los 32 s, anotar «se apaga solo»: la PCB tendrá que corregirlo |
| 15 | Funciona con batería | La palanca prende los LEDs 4 y 5, y S2 el LED 1 |
| 16 | Apagado | Dos pulsaciones cortas de KEY apagan la salida |

Con la batería no hay monitor serie. Los LEDs son la evidencia.

### 7.4 Evidencia

| Qué | Nombre del archivo |
|---|---|
| Video de menos de un minuto con las comprobaciones 5 a 10 | En YouTube (no en el repositorio), con el enlace en 7.6 |
| Foto del monitor serie con X o Y en un extremo y `temp=` visible | `fotos/prueba_7dic_monitor.jpg` |
| Foto del montaje completo, con los cables visibles | `fotos/prueba_7dic_montaje.jpg` |
| Foto o video corto con la batería y los LEDs encendidos pasados los 32 s | `fotos/prueba_7dic_bateria.jpg` |

Cada resultado se anota con el número de la comprobación (1 a 16): «pasa», «falla» o «no se probó», y qué se vio.

### 7.5 Si algo falla

| Síntoma | Causa probable | Qué hacer |
|---|---|---|
| El monitor serie no muestra nada | «USB CDC On Boot» quedó en «Disabled», o el puerto no es el de la C3 | Revisar el menú Herramientas y el puerto con `ls -l /dev/serial/by-id/`, y volver a cargar |
| «Puerto ocupado» al abrir el monitor o cargar | Otro programa tiene el puerto abierto | Cerrar otros monitores serie. Si sigue: `sudo systemctl stop ModemManager` |
| `Sin '?' de la FPGA en 1 s` | No llega la solicitud: cable del pin 29 a GPIO20, GND común, o la FPGA sin diseño | Revisar ese cable y GND, y repetir `make config-flash` |
| `respuestas` sube pero el LED 0 está apagado | La respuesta no llega a la FPGA: cable de GPIO21 al pin 30 | Cambiar ese cable |
| X y Y quedan en 4095, o no se mueven | El joystick no tiene 3V3 o GND (el 2 de diciembre fue un cable de GND roto) | Cambiar los cables de alimentación del joystick |
| A la derecha se prende el LED 5 y no el 4 | El joystick está montado al revés | Poner `INVERTIR_X` (o `INVERTIR_Y`) en `true` y volver a cargar |
| `temp=` pasa de 70 °C o la C3 quema al tocarla | La radio calienta la C3 | Desconectarla. Revisar que la línea de estado muestre `temp=`: si no, la C3 tiene el programa viejo, sin la potencia de 8,5 dBm. Si sigue igual con 8,5 dBm, usar el plan B (7.1) |
| Con la batería, todo se apaga cerca de los 32 s | El mando consume menos de 45 mA y el módulo lo corta | Anotarlo: la PCB tendrá que mantener el consumo encima de ese límite |
| Con la batería la FPGA no hace nada | La Tang Nano no tiene el diseño en su flash | `make config-flash` con el USB y repetir |

### 7.6 Resultados

**1 de diciembre, con una ESP32 normal.** La ESP32-C3 todavía no funcionaba, así que se usó una ESP32 normal con [`mando_esp32_sin_radio.ino`](esp32/mando_esp32_sin_radio/mando_esp32_sin_radio.ino): el mismo programa, con otros pines y la radio apagada. Para probar la FPGA no hace falta la radio, porque la ESP32 responde los `?`, recibe las tramas y las muestra en el monitor serie.

| Comprobación | Resultado |
|---|---|
| Solicitudes | `respuestas` sube 50 en cada línea: la ESP32 responde 100 `?` por segundo |
| Tramas | `reenviadas` sube igual: 100 tramas por segundo con el XOR correcto, unas 27 000 seguidas |
| Tramas descartadas | `descartadas` = 1 desde el arranque y no sube más; lo más probable es que la ESP32 empezara a escuchar a mitad de una trama |
| Ejes | Con la palanca en una esquina, el monitor muestra X = 127 y Y = −127. Esos valores vienen de la trama que armó la FPGA, así que el dato hizo el camino completo: ESP32, joystick de la FPGA, empaquetador y de vuelta a la ESP32 |
| Botón, golpes, fallas y batería | No se probaron ese día |

**2 de diciembre, con la ESP32-C3 Super Mini.** Primero se probó la C3 sola, sin la FPGA: USB, LED, ADC de los dos ejes, botón, UART1 con GPIO20 unido a GPIO21 y búsqueda de redes Wi-Fi. Todo respondió, y con la radio apagada la temperatura interna se quedó en unos 37 °C. Después, con `mando_c3.ino` todavía sin el cambio de potencia y con la FPGA:

| Comprobación | Resultado |
|---|---|
| Solicitudes y tramas | `respuestas` y `reenviadas` suben 50 en cada línea, igual que con la ESP32 normal |
| Radio | `fallos` = 0: la C3 acepta cada envío por ESP-NOW. Falta comprobar que lleguen a la consola |
| Ejes | Con la palanca quieta el monitor muestra X = 0 y Y = 0, como se espera; no se alcanzó a moverla |
| Temperatura | La C3 se calentó rápido con la radio enviando 100 tramas por segundo a la potencia de fábrica. Por eso el programa ahora transmite a 8,5 dBm |

Una de las dos ESP32-C3 del equipo se calentó en la primera prueba y está por revisar.

## 8. PCB v1

La PCB v1 lleva la Tang Nano 9K, la ESP32-C3, el BMI160, el joystick, el módulo MH-CD42 y la batería en una sola placa. El diseño de la FPGA es el mismo de la protoboard; [`rtl/placas/pcb_v1/`](rtl/placas/pcb_v1/) agrega lo que solo existe en la PCB.

### 8.1 Pines nuevos

Revisados contra el cobre de la PCB. La posición 1 del zócalo de la Tang es el pad cuadrado marcado «pin 38», junto a su USB-C. El resto de pines es igual a la sección 4.

| Señal | Tang Nano 9K | Va a | Qué hace |
|---|---|---|---|
| `btn_a` | 38 | SW2 y J5 (botón A de la tapa) | Se suma al golpe, igual que S2 |
| `btn_b` | 37 | SW3 y J6 (botón B de la tapa) | Se suma al botón del joystick |
| `led_tapa` | 36 | R3 y D3 (LED de la tapa) | Fijo: hay comunicación. Se apaga: golpe o botón. Parpadea: sin comunicación |

Los botones cierran a GND y usan la resistencia interna de la FPGA (`PULL_MODE=UP`). Cada uno pasa por [`antirrebote.v`](rtl/placas/pcb_v1/antirrebote.v): la salida solo cambia si la entrada se queda igual 10 ms, así un toque cuenta una sola vez. A y B se suman a los bits que ya existían, así que la trama y la consola no cambian.

En la ESP32-C3 los pines son los mismos de la sección 4: X en GPIO0, Y en GPIO1, botón en GPIO10, y la UART en GPIO20 y GPIO21. El programa no cambia.

### 8.2 Prueba

Igual que 7.1 a 7.3, con `make config-flash` (la placa por defecto ya es la PCB) y estas comprobaciones extra. Para cargar y ver la ESP32-C3 sin el IDE de Arduino están [`scripts/cargar_c3.sh`](scripts/cargar_c3.sh) (carga el `.merged.bin` que exporta Arduino) y [`scripts/monitor.sh`](scripts/monitor.sh) (`c3` o `tang`).

| # | Comprobación | Qué debe pasar |
|---|---|---|
| 17 | LED de la tapa | Encendido fijo con la C3 respondiendo. Con el botón RST de la C3 oprimido 2 s, parpadea; al soltarlo vuelve a quedar fijo |
| 18 | Botón A | LED 1 y `A=1`; el LED de la tapa se apaga mientras se presiona |
| 19 | Botón B | LED 2 y `B=1`; el LED de la tapa se apaga mientras se presiona |
| 20 | Batería en la PCB | Con los USB desconectados, un toque de KEY enciende todo y sigue encendido 2 minutos |

### 8.3 Resultados (15 de diciembre de 2026)

En la mañana, en la mesa de trabajo:

| Comprobación | Resultado |
|---|---|
| Comunicación ESP32-C3 y FPGA | Pasa: 100 tramas por segundo; más de 54 000 tramas con `descartadas=0` y `fallos=0` (mando 1) |
| Palanca | Pasa: X de −126 a 127 e Y de −127 a 126, y vuelve a 0 al soltarla |
| Botones A y B, y botón de la palanca | Pasa: `A=1` y `B=1` en las tramas |
| LED de la tapa | Pasa: fijo con comunicación y se apaga con cada golpe o botón |
| Golpe de la IMU | Pasa con un golpe seco; para el juego se bajó el umbral (8.4) |
| Batería | Pasa en el mando 1 |
| Mando 2 (jugador 2) | Pasa por USB; 1,6 % de envíos fallidos por radio con los dos mandos encendidos |
| Llegada a la consola | Pasa con el jugador 1: `STATUS` = 1 y `JOY1` sigue la palanca y los botones |

En la tarde, con la consola y en la presentación:

| Comprobación | Resultado |
|---|---|
| Jugador 1 en el juego | Pasa: se jugó con el mando 1, con los ejes invertidos (sección 8.5) |
| Jugador 2 | No pasa. Primero, con una ESP32-C3 nueva el botón de la palanca se leía siempre oprimido: el escudo quedaba activo y el personaje no se movía; para eso se agregó la opción sin click (8.5). Después, las C3 de repuesto dejaron de aparecer por USB y no se pudieron cargar, así que se probó la ESP32 DevKit (8.6). Al final, la FPGA del mando 2 recibía los datos de la palanca (sus LEDs cambiaban), pero el jugador 2 no aparecía en la pantalla. Según la prueba, la falla está en las pistas de la PCB del mando 2; falta medir su continuidad para confirmarlo |
| Dos mandos al tiempo | No se logró, por la falla del mando 2 |
| Juego con un solo mando | El juego original exige los dos mandos; para la presentación se usó un parche que lo deja arrancar con uno ([`../integracion/juego_g6/`](../integracion/juego_g6/)) |

### 8.4 Umbral del golpe

El detector del G3 compara la energía del movimiento (giroscopio más cambio de aceleración) con un umbral de 65 000. En la PCB solo disparaba con un golpe muy fuerte, y el juego espera un golpe con un movimiento normal del mando. Con 20 000 todavía costaba, así que `UMBRAL_GOLPE` de [`mando.v`](rtl/mando.v) quedó en 10 000. Con 7 000 es más sensible; más bajo empieza a disparar solo al mover el mando.

### 8.5 Opciones para la prueba con la consola

En la prueba del 15 de diciembre hicieron falta dos ajustes que no cambian el diseño, solo cómo se usa. Los dos se eligen al sintetizar o al compilar, sin editar archivos, y con los valores por defecto el mando queda igual que antes.

| Opción | Para qué | En la FPGA | En la ESP32-C3 |
|---|---|---|---|
| Ejes invertidos | La palanca quedó montada de forma que arriba salía abajo y derecha salía izquierda. La trama lleva −X y −Y | `make syn INVERTIR=1` (parámetro `INVERTIR_EJES` de `mando.v`) | `#define INVERTIR_X true` y `#define INVERTIR_Y true` |
| Sin click | Si el botón de la palanca se lee siempre oprimido, el escudo queda activo y el personaje no se mueve. Con la opción se ignora el click y el escudo queda en el botón B | `make syn CLICK=0` (parámetro `USAR_CLICK`) | `#define USAR_CLICK false` |

- **Una inversión, no dos.** Si se invierte en la FPGA y también en la C3, las dos se cancelan y los ejes quedan como al principio. La de la FPGA es la más práctica, porque la Tang siempre se deja cargar.
- Cada combinación tiene su carpeta: `make syn INVERTIR=1` deja `build/pcb/j1_inv/mando.fs` y `make syn JUGADOR=2 CLICK=0` deja `build/pcb/j2_sinclick/mando.fs`. El archivo `jugador.txt` de cada carpeta dice con qué opciones se hizo.
- `make sim INVERTIR=1 CLICK=0` simula con las mismas opciones. Las cuatro combinaciones pasan 485 comprobaciones. Para saber si las pruebas de verdad miran las opciones, se simuló un `mando.v` que las ignora: fallan 30 comprobaciones con los ejes y 19 con el click.

| Síntesis en la PCB v1 | LUT4 | Frecuencia máxima |
|---|---|---|
| Jugador 1, sin opciones | 1510 (17 %) | 42,05 MHz |
| Jugador 1, ejes invertidos | 1529 (17 %) | 47,21 MHz |
| Jugador 2, sin click | 1509 (17 %) | 45,43 MHz |

El reloj es de 27 MHz, así que las tres cumplen los tiempos. Invertir agrega 20 ALU y 19 LUT4, lo que ocupan los dos restadores que calculan −X y −Y.

### 8.6 Respaldo con ESP32 DevKit

Varias ESP32-C3 Super Mini dejaron de aparecer por USB y no se pudieron cargar. Como respaldo, [`esp32/mando_esp32_devkit/`](esp32/mando_esp32_devkit/mando_esp32_devkit.ino) tiene el mismo programa de la C3 para una ESP32 DevKit, la placa grande con el ESP32 clásico. La DevKit se conecta con cables al zócalo de la C3 en la PCB, con la C3 afuera.

| Hueco del zócalo (pin de la C3) | Pin de la DevKit | Qué lleva |
|---|---|---|
| 0 | D34 | Eje X. Del ADC1: el ADC2 deja de funcionar con el Wi-Fi encendido |
| 1 | D35 | Eje Y |
| 10 | D27 | Click de la palanca |
| 3V3 | 3V3 | Alimentación del joystick, que antes daba la C3 |
| GND | GND | Tierra común |
| 20 | D16 (RX2) | Solicitudes y tramas que salen del pin 29 de la Tang |
| 21 | D17 (TX2) | Paquete del joystick hacia el pin 30 de la Tang |
| 5V | Nada | La DevKit se alimenta por su propio USB |

- **RX0, TX0 y VIN quedan sin nada.** RX0 y TX0 son los pines del USB. Un cable en uno de ellos corta la carga del programa, y esptool lo dice con «No more data to read» o «The serial TX path seems to be down».
- En algunas DevKit los pines dicen D16 y D17 en vez de RX2 y TX2: son los mismos.
- Para cargarla: en el IDE de Arduino, placa «ESP32 Dev Module» y «Exportar binario compilado»; después `bash scripts/esp32.sh cargar programa.merged.bin`, con la DevKit sin cables al mando. `bash scripts/esp32.sh monitor` abre su monitor.
- El script busca la DevKit por su chip USB (CP2102, CH340 o CH9102). Lo hace así porque el depurador de la Tang Nano 9K también aparece como `/dev/ttyUSB0`: un script que use el primer `/dev/ttyUSB` que encuentre le puede cargar el programa a la Tang en vez de a la DevKit.

**Estado:** el programa compila. En la prueba del 15 de diciembre el jugador 2 no llegó a la pantalla (8.3), así que este respaldo no queda comprobado.

## 9. Autoría

El código y la documentación de esta carpeta son aporte de James Velásquez, con el uso de IA que declara el [README del equipo](../README.md#uso-de-herramientas-de-ia), salvo las copias de otros grupos que señala la tabla de la sección 1. El commit `3138545` del 15 de diciembre de 2026 («G5 mando: soporte para la PCB v1 y resultados de la prueba»: `rtl/placas/pcb_v1/`, los cambios de `mando.v` y `tb_mando.v`, los scripts y la sección 8) aparece en git a nombre de `agonzalezva1` (Andrés González) porque se subió desde su cuenta mientras James solo tenía el celular. El trabajo de ese commit es de James. Cómo se unió el mando con la consola está en [`../integracion/README.md`](../integracion/README.md).
