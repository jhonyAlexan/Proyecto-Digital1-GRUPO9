# Mando completo: joystick, IMU y empaquetador

> **Estado:** En progreso. El mando completo pasa su testbench (446 comprobaciones) y la síntesis para la Tang Nano 9K; falta la prueba en la placa (sección 7).

## 1. Qué hay en esta carpeta

Aquí se junta en una sola FPGA todo lo que va dentro de un mando: el joystick, la IMU y el empaquetador que arma la trama para la consola. La ESP32-C3 del mando hace dos trabajos: lee el joystick con su ADC y reenvía las tramas a la consola por ESP-NOW.

| Bloque | Archivo | Origen | Cambios |
|---|---|---|---|
| Unión del mando | [`rtl/mando.v`](rtl/mando.v) | G5 | Nuevo |
| Cuándo sale la trama | [`rtl/ventana_tramas.v`](rtl/ventana_tramas.v) | G5 | Nuevo |
| Joystick | [`../joystick/rtl/`](../joystick/rtl/) | G5 | Ninguno: se usa desde su carpeta |
| IMU lista para integrar | [`rtl/imu_golpe.v`](rtl/imu_golpe.v) | G5, a partir del `top.v` del G3 | Sin la UART hacia el PC ni los LEDs, con los tiempos como parámetros |
| Maestro SPI y detector de golpe | [`rtl/g3/`](rtl/g3/) | Copia del G3 | Ninguno |
| Empaquetador y UART | [`rtl/g1/`](rtl/g1/) | Copia del G1 | Una entrada `disparo` en el empaquetador, marcada «Cambio del G5» |
| Prueba en la Tang Nano 9K | [`rtl/placas/tangnano9k/`](rtl/placas/tangnano9k/) | G5 | Nuevo |
| Programa de la ESP32-C3 | [`esp32c3/mando_c3/mando_c3.ino`](esp32c3/mando_c3/mando_c3.ino) | Copia del G1 | Ninguno |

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
| Todo el tiempo | | La solicitud y la trama nunca salen a la vez |

Resultado:

```text
IMU: 1488 lecturas de registros. Golpes en tramas: 1 por la IMU, 2 por S2.
Tramas: 3 con X = +70, 18 con X = -127, 3 con X = +10; 11 sin respuesta de la C3.
24 solicitudes, 12 respuestas, 24 tramas, 446 comprobaciones bien, 0 fallan == PASA
```

Para comprobar que el testbench detecta errores, se probó con la trama casi encima del `?` (retardo de 100 ciclos): da NO PASA y marca que la solicitud y la trama salen a la vez.

## 6. Síntesis

```bash
cd rtl
make syn
make recursos
```

| Recurso | Usado |
|---|---|
| IOB | 15 de 276 |
| LUT4 | 1414 de 8640 (16 %) |
| ALU | 488 de 6480 |
| DFF | 516 de 6480 |
| Frecuencia máxima | 44,65 MHz (el reloj es de 27 MHz) |

## 7. Prueba en la placa

1. **ESP32-C3.** Abrir [`mando_c3.ino`](esp32c3/mando_c3/mando_c3.ino) en el IDE de Arduino, con la placa «ESP32C3 Dev Module» y «USB CDC On Boot: Enabled». `JUGADOR` en 1 y `SIN_FPGA` en `false`. Cargarlo sin tocar la palanca, porque al encender mide el centro.
2. **FPGA.** `make config` en `rtl/`.
3. **Cables.** Los de la sección 4, con todo desconectado. GND común entre las dos placas y el sensor.
4. **Qué debe verse:**

| Comprobación | Qué debe pasar |
|---|---|
| Comunicación | LED 0 encendido |
| Tramas | LED 3 se prende y se apaga; el monitor serie de la ESP32-C3 (115 200) muestra `respuestas` y `reenviadas` subiendo, unas 100 por segundo cada una |
| Ejes | Al mover la palanca, los LEDs 4 y 5 y los valores X e Y del monitor serie cambian |
| Botón | LED 2 y `B=1` en el monitor serie |
| Golpe de prueba | Al presionar S2: LED 1 y `A=1` en el monitor serie |
| Golpe con la IMU | Al sacudir el BMI160: LED 1 y `A=1` durante unos 150 ms |
| Falla y recuperación | Al soltar el cable del pin 29, el LED 0 se apaga; al reconectarlo vuelve |
