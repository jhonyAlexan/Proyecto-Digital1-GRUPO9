# Periférico: Mandos (comunicación inalámbrica y UART)

Cada jugador tiene un mando inalámbrico. El mando arma una trama de 8 bytes con el joystick, el botón y el golpe, y la envía por bluethooth a la consola. Allí una ESP32 la reenvía por una línea UART a la FPGA, y el periférico `peripheral_mandos` la recibe, la valida y deja la última muestra de cada jugador en registros que el procesador femtoRV32 lee en la región `0x0047`.

> **[Diagrama pendiente]** Recorrido de un dato: mando (ESP32-C3) → ESP-NOW → ESP32 de la consola → UART → `peripheral_mandos` → femtoRV32.

El documento sigue el diseño descendente: teoría (1), funcionamiento (2), diseño (3), Verilog (4), simulación (5) e implementación en placa (6). El estado de cada sección está en el [README del equipo](../README.md).

## 1. Marco teórico

> **Estado:** Hecho.

Esta sección sigue el camino del dato: cómo se empaqueta (1.1), cómo viaja por radio (1.2), cómo viaja por la línea serie (1.3), con qué margen de reloj se recibe (1.4), cómo se protege la FPGA de una entrada asíncrona (1.5) y cómo llega al procesador (1.6). La 1.7 resume la forma de diseño que se usa en la sección 3 (ruta de datos, unidad de control y ASMD), la 1.8 explica por qué el G1 cambió su protocolo anterior por esta trama y la 1.9 reúne las decisiones. Lo que lleva un número entre corchetes viene de la fuente con ese número en las referencias; las demás cifras las calculamos nosotros con los datos del texto, y se pueden repetir.

### 1.1 Trama binaria con cabecera y checksum

Una línea serie solo entrega bytes sueltos. Para saber qué byte es X y cuál es Y, el receptor necesita *entramar*: reconocer dónde empieza un paquete y en qué posición está cada campo. La trama usa tres recursos:

- **Cabecera fija** (`0xAA`). Marca el comienzo. Su patrón `1010 1010` alterna bits, así que no se confunde con la línea en reposo (todo unos) ni con un cero.
- **Posición fija.** Después de la cabecera, el campo se sabe por el número de byte, no por su valor. Por eso un `0xAA` dentro de los datos (por ejemplo X = −86) no se toma como cabecera.
- **Checksum XOR** de los bytes 1 a 6. Es una paridad longitudinal: cada bit del checksum es la paridad de esa columna de bits. Detecta cualquier error de un solo bit y cualquier número impar de errores en una misma columna; no detecta dos errores en la misma columna, que se cancelan. Para tramas de 8 bytes que se repiten 30 veces por segundo es suficiente: una trama mala que pase solo dura 33 ms.

Los ejes X e Y van en **complemento a dos** de 8 bits: de `0x00` a `0x7F` son 0 a +127 y de `0x81` a `0xFF` son −127 a −1 (por ejemplo `0x9C` = 156 − 256 = −100). Se deja fuera −128 (`0x80`) para que el rango sea simétrico. En C basta un `int8_t` para recuperar el signo, sin ninguna cuenta.

Además, un **plazo** entre bytes (1 ms) descarta una trama que quedó a medias, para que el siguiente `0xAA` vuelva a sincronizar el receptor [1].

### 1.2 Enlace inalámbrico: ESP-NOW

ESP-NOW es un protocolo de Espressif que envía paquetes cortos (hasta 250 bytes) directamente entre ESP32, sobre la radio de Wi-Fi y sin router ni conexión previa [4]. Admite envío a la dirección de difusión, de modo que la ESP32 de la consola recibe los dos mandos sin emparejarlos ni escribir direcciones MAC.

Se eligió en lugar de Bluetooth clásico (el perfil serie que usaba la versión anterior del G1) por dos razones: con `BluetoothSerial` una ESP32 mantiene un solo enlace a la vez, y se necesitan dos jugadores; y la ESP32-C3 Super Mini que el G5 pone en el mando no tiene Bluetooth clásico, solo Bluetooth LE y Wi-Fi [5].

### 1.3 UART 8N1

Entre la ESP32 de la consola y la FPGA hay una sola línea, sin reloj. Cada byte viaja como un carácter **8N1**: un bit de inicio en 0, ocho bits de datos empezando por el menos significativo, sin paridad, y un bit de parada en 1 [1]. En reposo la línea vale 1. A 115 200 baudios:

| Magnitud | Valor |
|---|---|
| Duración de un bit | 1 / 115 200 = 8,68 µs |
| Un byte (10 bits) | 86,8 µs |
| Una trama (8 bytes) | 694 µs |
| Uso de la línea con 2 mandos a 30 tramas/s | 60 × 694 µs = 41,7 ms por segundo, un 4,2 % |

Si el bit de parada llega en 0 hay un **error de trama**: el byte no es confiable y además la línea puede estar pegada en 0, así que el receptor espera a que vuelva a 1 antes de buscar otro inicio.

### 1.4 Reloj del receptor y muestreo a mitad de bit

Transmisor y receptor tienen relojes distintos. El receptor se sincroniza con el flanco de bajada del bit de inicio y desde ahí cuenta ciclos de su propio reloj: espera medio bit para quedar en el centro del inicio y luego un bit entero entre muestras. Así cada bit se lee en su centro [1], [2].

Con `CLK_HZ` = 27 MHz, un bit dura `CPB` = 27 000 000 / 115 200 = 234 ciclos (234,375 exactos) y medio bit `HALF` = 117. Redondear `CPB` hace que el receptor cuente bits un 0,16 % más cortos, muy por debajo del margen que se calcula abajo.

La última muestra (el bit de parada) se toma 9,5 bits después del flanco de inicio. Para que caiga todavía dentro de ese bit, el error acumulado debe ser menor que medio bit: la diferencia total entre los dos relojes tiene que ser menor que 0,5 / 9,5 = 5,3 %. Si se descuentan los 3 ciclos de incertidumbre al detectar el inicio (sección 1.5), quedan (0,5 − 3/234) / 9,5 ≈ 5,1 %. Como ese margen se reparte entre los dos extremos, se suele pedir que cada reloj esté a menos de la mitad [2]. El testbench prueba la ESP32 con su reloj 2 % lento y 2 % rápido (caso 12).

### 1.5 Entrada asíncrona: sincronizador de dos flip-flops

`uart_rx` cambia sin relación con el reloj de la FPGA. Si cambia justo en el flanco, el primer flip-flop que la capture puede quedar un tiempo en un valor intermedio (metaestabilidad). La solución estándar es pasarla por dos flip-flops en serie: el segundo ve una señal que ya tuvo un ciclo completo para estabilizarse [3]. Cuesta 2 ciclos de retardo (74 ns a 27 MHz), que frente a un bit de 8,68 µs no importa. Toda la lógica del receptor usa la señal sincronizada, `rx_in`.

### 1.6 Periférico mapeado en memoria

El femtoRV32 no tiene instrucciones de entrada y salida: lee y escribe direcciones [6]. Un periférico mapeado en memoria ocupa una ventana de direcciones, y el decodificador del SoC (`chip_select.v`) activa su `cs` cuando el procesador accede a ella. La región de los mandos es `0x0047` (`mem_addr[31:16]`), que es la que ya usan el G5 en su documentación y el G6 en `firmware/hardware.h`. Para el juego, el periférico es solo un mapa de tres registros; no necesita saber nada de la radio ni de la UART.

### 1.7 Ruta de datos, unidad de control y ASMD

Un circuito digital que hace una tarea por pasos se puede separar en dos partes [1]:

- La **ruta de datos** guarda y transforma valores: registros, contadores, registros de desplazamiento, sumadores y comparadores. No decide nada; solo ejecuta la transferencia que le ordenan y entrega condiciones (por ejemplo, «el contador llegó a 233»).
- La **unidad de control** es una máquina de estados finitos (FSM). Con su estado actual y las condiciones que le da la ruta de datos decide qué transferencia ocurre en el siguiente flanco.

A esa unión se le llama FSMD. En una máquina de **Moore** las salidas dependen solo del estado; en una de **Mealy** dependen también de las entradas. Aquí se usan salidas registradas: los pulsos como `rx_valid` se calculan en una transición y aparecen en el ciclo siguiente durante un solo ciclo, así que no tienen glitches.

El **ASMD** (algorithmic state machine with datapath) es el diagrama que describe un FSMD. Cada bloque es un estado y dura un ciclo de reloj; los rombos son decisiones sobre las entradas o las condiciones, y las cajas de salida condicional indican qué registros se cargan en ese ciclo, escritas como transferencias (`r_cnt ← r_cnt + 1`). Todas las transferencias de un bloque ocurren a la vez, en el flanco con que termina el ciclo. Por eso un ASMD se traduce casi línea por línea a un `always @(posedge clk)` con un `case` sobre el estado, y la tabla de transferencias de 3.6 sale directamente del Verilog.

### 1.8 Por qué esta trama y no los protocolos anteriores del G1

El G1 tuvo antes tres protocolos: texto a 9600 baudios (V1), pares de 2 bytes dirección/valor (Propuesta) y 4 bytes con ejes de 12 bits. Ninguno coincidía con el que ya usan el G5 y el G6, y los pares de dirección/valor tienen un problema propio: X e Y llegan en mensajes distintos, así que el juego puede leer una X nueva con una Y vieja. La trama de 8 bytes trae todos los campos de un jugador juntos y con checksum, y el periférico los copia en el mismo flanco. Por eso el G1 adoptó la trama acordada con el G5 y el G6, y el código de Cesar Jaramillo (`uart_8n1`, `desempaquetador`) se adaptó a ella.

### 1.9 Decisiones de diseño

| Tema | Decisión | Se aplica en |
|---|---|---|
| Enlace inalámbrico | ESP-NOW por difusión; 3 ESP32-C3 (dos mandos y la consola) | 2.1 y 2.2 |
| Línea hacia la FPGA | UART 8N1 a 115 200 baudios, un solo pin, 3,3 V | 2.2 y 3.2 |
| Trama | 8 bytes: `0xAA`, jugador, secuencia, X, Y, shield, punch, XOR de 1 a 6 | 2.3 y 3.6 |
| Recepción | Sincronizador de 2 FF; inicio verificado a `HALF`; datos en el centro de cada bit | 2.3.3 y 3.6 |
| Errores | Stop en 0, checksum malo, jugador inválido y trama cortada (plazo de 1 ms) se descartan sin tocar los registros | 2.5 y 3.6 |
| Registros | `JOY1_DATA`, `JOY2_DATA` y `STATUS` desde `0x00470000`, solo lectura, coherentes por jugador | 2.4 y 3.2 |
| Reloj | 27 MHz, el de la Tang Nano 9K, único reloj del diseño (`CLK_HZ` = 27 000 000) | 2.3 y 4.1 |
| Pin de la UART | Parámetro de placa en el `.cst`: hoy el 33, pendiente con el G4 | 3.2 y 6 |

## 2. Fundamento

> **Estado:** Hecho.

### 2.1 Principio de funcionamiento

El procesador no recibe nada byte a byte. Solo lee tres registros cuando lo necesita. Todo el trabajo de recepción lo hace el periférico por su cuenta:

1. En cada mando, la FPGA le pide la lectura del joystick a la ESP32-C3 con `?` cada 10 ms (montaje del G5), junta X, Y, botón y golpe (G3) en la trama y la envía con el empaquetador unas 30 veces por segundo. La ESP32-C3 responde las solicitudes y reenvía cada trama válida por ESP-NOW.
2. La ESP32 de la consola recibe las tramas de los dos mandos, revisa cabecera, jugador y checksum, y reenvía las buenas sin cambios por su UART.
3. En la FPGA, el receptor UART saca un byte cada 86,8 µs. El desempaquetador los recorre por posición, guarda los campos en latches y acumula el XOR.
4. Si el checksum coincide y el jugador es 1 o 2, copia los cinco campos de ese jugador en un solo flanco y marca `P1_VALID` o `P2_VALID`.
5. Cuando el juego ejecuta `lw` en `0x0047_0000`, el periférico entrega `JOY1_DATA` en el ciclo siguiente.

Las cifras de esta sección son las de `CLK_HZ` = 27 MHz, el reloj de la Tang Nano 9K y el único que usa el diseño.

### 2.2 Conexiones

La FPGA solo recibe: la ESP32 es la que transmite. La línea va a un pin de la FPGA configurado como LVCMOS33 con pull-up, para que en reposo valga 1 aunque la ESP32 esté apagada.

```
ESP32-C3 de la consola                     Tang Nano 9K (peripheral_mandos)
GPIO21 (UART1 TX)   ─────────────────────► uart_rx   pin 33 (pendiente con el G4)
GPIO20 (UART1 RX)   ◄ ─ ─ ─ ─ ─ ─ ─ ─ ─ ─  opcional: solicitud '?' del montaje del G5
GND                 ─────────────────────► GND       tierra común
5 V (USB)                                  la ESP32 se alimenta por su USB o por 5 V de la placa
```

| Señal | Desde | Hacia | Nivel | Notas |
|---|---|---|---|---|
| `uart_rx` | GPIO21 de la ESP32-C3 | Pin de la FPGA (hoy 33) | 3,3 V | 115 200 8N1, reposo en 1 |
| GND | GND de la ESP32 | GND de la Tang Nano | — | Obligatoria: sin tierra común la línea no tiene referencia |

La ESP32 y el banco de la FPGA trabajan a 3,3 V, así que no hace falta adaptar niveles. Los pines del mando (joystick en GPIO0 y GPIO1, botón en GPIO10, UART1 con la FPGA del mando en GPIO20 y GPIO21) están en `esp32/esp32c3_mando/esp32c3_mando.ino` y los acordó el G5 para su PCB (issue #21). Por la línea GPIO20 llegan de la FPGA del mando tanto los `?` como las tramas del empaquetador; la C3 trata un `0x3F` como solicitud solo cuando no hay una trama abierta y descarta una trama que se corta por más de 3 ms.

### 2.3 Diagrama de tiempos

> **Estado:** Transmisión lista (3 diagramas). Recepción: 2.3.1 y 2.3.2 listos; falta el 2.3.3.

Parámetros: `CLK_HZ` = 27 MHz, 115 200 baudios, `CPB` = 234, `HALF` = 117, plazo = 27 000 ciclos.

| Magnitud | Valor |
|---|---|
| Período de `clk` | 37,04 ns |
| Un bit | 234 ciclos = 8,67 µs (el receptor) / 8,68 µs (la ESP32) |
| Un byte 8N1 | 10 bits = 86,8 µs |
| Una trama | 80 bits = 694 µs |
| Del inicio de la trama a `JOY1_DATA` nuevo | 79,5 bits + 2 ciclos ≈ 690 µs (medido en `tb_mandos.vcd`) |
| De `cs` y `rd` en 1 a `d_out` válido | 1 ciclo (medido en `tb_soc_mandos.vcd`) |

La trama tiene siempre 8 bytes. Con los valores del caso 2 del testbench (jugador 1, secuencia 17, X = −100, Y = +50, shield = 1, punch = 0):

| Byte | Campo | Valor | Significado |
|---|---|---|---|
| 0 | Cabecera | `0xAA` | Inicio de trama |
| 1 | Jugador | `0x01` | 1 o 2; cualquier otro valor se descarta |
| 2 | Secuencia | `0x11` | Contador de 8 bits que sube en cada trama (17) |
| 3 | X | `0x9C` | −100 en complemento a dos |
| 4 | Y | `0x32` | +50 |
| 5 | Shield | `0x01` | Bit 0: botón del joystick presionado |
| 6 | Punch | `0x00` | Bit 0: golpe de la IMU |
| 7 | Checksum | `0xBF` | XOR de los bytes 1 a 6 |

El checksum se calcula byte a byte: `01 ⊕ 11 = 10`, `10 ⊕ 9C = 8C`, `8C ⊕ 32 = BE`, `BE ⊕ 01 = BF`, `BF ⊕ 00 = BF`. Es la misma secuencia que sigue el registro `xor_l` dentro del desempaquetador.

En los bytes 5 y 6 solo cuenta el bit 0; los otros siete bits entran al checksum pero no a los registros.

La trama recorre dos lados: el **transmisor** (en el mando: `empaquetador.v` arma los 8 bytes y la parte TX de `uart_8n1.v` los saca por el cable) y el **receptor** (en la consola: la parte RX de `uart_8n1.v` lee cada byte y `desempaquetador.v` revisa la trama). Los diagramas se separan igual.

#### Transmisión (empaquetador + UART TX)

Diagramas hechos en WaveDrom; el código de cada uno está en [documentacion/wavedrom/](documentacion/wavedrom/) y se puede pegar en https://wavedrom.com/editor.html. Los tiempos se comprobaron simulando `empaquetador.v` con `uart_8n1.v`.

##### Un byte en el cable

![Transmisor: un byte](documentacion/DIAGRAMA%20DE%20TIEMPOS%20TRANSMISOR%20BYTE.png)

El empaquetador pone el byte en `tx_data` y da un pulso de un ciclo en `tx_start`. En ese mismo ciclo sube `tx_busy` (ocupado) y en el siguiente la UART baja el cable: bit de inicio. Después salen `b0`…`b7` (para `0x11`: `1 0 0 0 1 0 0 0`, LSB primero) y el stop en 1, cada uno de 234 ciclos (`T_START` → `T_DATA` → `T_STOP`). Al terminar el stop, `tx_busy` vuelve a 0.

##### Trama completa

![Transmisor: trama completa del caso 2](documentacion/DIAGRAMA%20DE%20TIEMPOS%20TRANSMISOR%20TRAMA.png)

En `S_SCAN` el empaquetador espera el periodo y congela la muestra del mando. Luego repite 8 veces `S_ADDR` (pone el byte `idx` y pide `tx_start`) y `S_ADDR_W` (espera a que `tx_busy` baje). Sale un byte cada 2343 ciclos (86,8 µs), la trama dura unos 694 µs y se repite cada 900 000 ciclos (33,3 ms, 30 tramas por segundo). Al mandar el checksum, el n° de envío (`seq`) sube de `0x11` a `0x12`.

##### Paso de un byte al siguiente (ciclo a ciclo)

![Transmisor: cambio de byte ciclo a ciclo](documentacion/DIAGRAMA%20DE%20TIEMPOS%20TRANSMISOR%20CAMBIO%20DE%20BYTE.png)

La UART termina el stop y baja `tx_busy`; el ciclo siguiente el empaquetador pasa a `S_ADDR` con `idx` + 1; el siguiente manda `tx_start` con el byte nuevo, y un ciclo después sale el bit de inicio. Entre un byte y otro la línea queda en 1 solo 2 ciclos.

#### Recepción (UART RX + desempaquetador)

##### 2.3.1 Un byte en la línea

![Diagrama de tiempos de un byte 8N1 en la línea: uart_rx, rx_in, r_sh y rx_valid](documentacion/2.3.1_Byte_Enviado_DT.png)

*Diagrama de tiempos de un byte 8N1 en la línea (`uart_rx`, `rx_in`, `r_sh`, `rx_valid`).*

El byte `0x11` (la secuencia del caso 2) ocupa 10 bits en la línea: inicio en 0, `b0`…`b7` = `1 0 0 0 1 0 0 0` (LSB primero) y parada en 1. `rx_in` va 2 ciclos detrás de `uart_rx` por el sincronizador. `r_sh` se llena por la izquierda (`80, 40, 20, 10, 88, 44, 22, 11`) y, con la parada en 1, sale `rx_valid` durante un ciclo con `rx_data` = `0x11`.

##### 2.3.2 Trama completa

![Diagrama de tiempos de la trama completa del caso 2](documentacion/2.3.2_Trama_Completa_DT.png)

*Diagrama de tiempos de la trama completa del caso 2 (`rx_valid`, `rx_data`, estado del desempaquetador, `xor_l`, `JOY1_DATA`, `STATUS`).*

Cada `rx_valid` entrega un byte. Después de `0xAA` el desempaquetador pasa a `S_VAL` y `xor_l` acumula los bytes 1 a 6: `01 → 10 → 8C → BE → BF → BF`. Con el byte 7 en `S_CHK` llega `BF`, igual a `xor_l`, así que se publica J1: `JOY1_DATA` = `0x1101329C` y, un ciclo después, `STATUS` = 1.

##### 2.3.3 Relación con el reloj

> **[Diagrama pendiente]** Muestreo a mitad de bit: cómo cuenta `r_cnt` dentro del bit de inicio y de cada bit de datos.

Un contador, `r_cnt`, marca el tiempo del receptor:

| Señal | Cómo se obtiene |
|---|---|
| `rx_in` | `uart_rx` después de dos flip-flops |
| Fin de medio bit | `r_cnt` = `HALF` − 1 en el estado START: si `rx_in` sigue en 0, el inicio era real |
| Fin de bit | `r_cnt` = `CPB` − 1 en DATA o STOP: se toma la muestra y `r_cnt` vuelve a 0 |
| `r_idx` | Cuenta los 8 bits de datos (0…7) |

`CPB`, `HALF` y el plazo de 1 ms (`T_MAX_CICLOS` = `CLK_HZ` / 1000 = 27 000 ciclos) se calculan en el Verilog a partir de `CLK_HZ` = 27 000 000, así que no hay números de ciclos escritos a mano.

### 2.4 Mapa de registros

Los registros ocupan la región `0x0047` (base `0x00470000`). Son de solo lectura.

| Dirección | Registro | Bits | Función |
|---|---|---|---|
| `0x00470000` | JOY1_DATA | 7:0 | X del jugador 1, con signo (−127…127, derecha positivo) |
| | | 15:8 | Y del jugador 1, con signo (arriba positivo) |
| | | 16 | shield: botón del joystick |
| | | 17 | punch: golpe de la IMU (G3) |
| | | 23:18 | 0 |
| | | 31:24 | Secuencia de la última trama válida |
| `0x00470004` | JOY2_DATA | 31:0 | Igual para el jugador 2 |
| `0x00470008` | STATUS | 0 | P1_VALID: llegó al menos una trama válida de J1 |
| | | 1 | P2_VALID: ídem J2 |
| | | 2 | UART_ERROR: hubo un byte con parada en 0 |
| | | 3 | CHECKSUM_ERROR: hubo una trama con checksum malo |
| `0x0047000C` en adelante | — | 31:0 | Se leen 0 |

Las banderas quedan en 1 hasta el reset. Las escrituras se ignoran en todas las direcciones. Se decodifica `addr[3:0]` completo, así que una lectura desalineada (por ejemplo `+0x1`) devuelve 0.

### 2.5 Criterios de comprobación

- **a.** `rx_valid` y `rx_frame_err` nunca valen 1 a la vez.
- **b.** Una trama válida se publica exactamente 1 ciclo después del `rx_valid` de su checksum.
- **c.** La bandera `P1_VALID` o `P2_VALID` sube 1 ciclo después de publicar.
- **d.** `JOY1_DATA` y `JOY2_DATA` solo cambian en el ciclo en que se publica ese jugador, y los cinco campos cambian juntos.
- **e.** `rx_valid` sale a la mitad del bit de parada: 9,5 bits después del flanco de inicio, con a lo sumo 5 ciclos de más (sincronizador y máquina).
- **f.** Con la trama del caso 2, `JOY1_DATA` = `0x1101329C`; con la del caso 3, `JOY2_DATA` = `0xC802817F`.
- **g.** Basura antes de `0xAA`, un `0xAA` dentro de los datos, checksum malo, jugador 3, trama cortada, parada en 0 y un pulso falso de 1 µs no cambian los registros, y la trama siguiente se recibe bien.
- **h.** Con la ESP32 2 % lenta o 2 % rápida la trama se recibe bien.
- **i.** Una lectura entrega el dato en el ciclo siguiente a `cs` y `rd`; una escritura no cambia nada; el offset `0xC` lee 0.
- **j.** Reset síncrono activo en alto: los registros y las banderas vuelven a 0, también a mitad de una trama.

Los criterios a a e se revisan en cada flanco de toda la simulación; los demás, en los casos de 5.1.

## 3. Etapa de diseño

### 3.1 Diagrama de caja negra

> **Estado:** Texto listo; falta el diagrama.

La caja negra muestra el periférico desde afuera. A la izquierda llegan las señales del bus del procesador y la línea serie de la ESP32; a la derecha sale el dato hacia el bus y, para depurar, las palabras armadas.

> **[Diagrama pendiente]** Caja negra de `peripheral_mandos` con las señales de la tabla de 3.2.

### 3.2 Características de la interfaz

> **Estado:** Hecho.

**Señales.** Los nombres son los mismos del Verilog.

| Señal | Dirección | Bits | Lado | Descripción |
|---|---|---|---|---|
| `clk` | Entrada | 1 | Bus | Reloj del SoC: 27 MHz en la Tang Nano 9K |
| `reset` | Entrada | 1 | Bus | Reinicio síncrono, activo en alto (en el SoC, `!resetn`) |
| `cs` | Entrada | 1 | Bus | `cs[7]` de `chip_select.v`: `mem_addr[31:16]` = `0x0047` |
| `rd` | Entrada | 1 | Bus | `mem_rstrb` del femtoRV32 |
| `wr` | Entrada | 1 | Bus | `\|mem_wmask`. No se usa: registros de solo lectura |
| `addr` | Entrada | 32 | Bus | `mem_addr`; se decodifica `addr[3:0]` |
| `d_in` | Entrada | 32 | Bus | `mem_wdata`. No se usa |
| `d_out` | Salida | 32 | Bus | Registro leído, registrado; va a `chip7_dout` |
| `uart_rx` | Entrada | 1 | Serie | TX de la ESP32 de la consola; reposo en 1 |
| `joy1_data`, `joy2_data` | Salida | 32 | Depuración | Las mismas palabras de los registros, para LEDs |
| `status` | Salida | 4 | Depuración | Las cuatro banderas |

**Parámetros.** `CLK_HZ` = 27 000 000 (el reloj de 27 MHz) y `BAUD` = 115 200. De ellos salen `CPB`, `HALF` y el plazo de 1 ms. El pin de `uart_rx` no es un parámetro del Verilog sino una línea del archivo de restricciones de la placa.

**Registros.** Son los de 2.4. Desde el firmware se usan así (`firmware/mandos.h`):

```c
#include "mandos.h"

mando_t j1 = mandos_leer(1);          /* una sola lectura de 32 bits: los campos son de la misma trama */
if (mandos_conectado(1)) {
    mover(j1.x, j1.y);                /* x, y: int8_t de -127 a 127 */
    if (j1.punch) golpear();
}
```

Es el mismo mapa que usa el G6 en `firmware/hardware.h` (`MANDOS_BASE`, `MANDO_J1`, `MANDO_J2`, `MANDOS_ESTADO`).

**Conexión eléctrica.**

| FPGA | ESP32-C3 de la consola | Nivel |
|---|---|---|
| `uart_rx` (pin 33, por confirmar) | GPIO21 (UART1 TX) | 3,3 V (LVCMOS33, pull-up) |
| GND | GND | Tierra común |

#### Conexión al SoC

El SoC elige el periférico por región: `chip_select.v` ya decodifica `0x0047` en `cs[7]`. Para que funcione, `SOC.v` declara `wire [7:0] cs` (antes `[6:0]`, y el bit 7 se perdía), instancia `peripheral_mandos` con `.CLK_HZ(CLK_FREQ)` y conecta su `d_out` a `chip7_dout`, que entra al multiplexor de lectura. Ese `SOC.v` está en `rtl/soc/SOC.v`; no se cambió `projecto/consola`.

> **[Diagrama pendiente]** Conexión al SoC: bus del femtoRV32, `chip_select.v`, `cs[7]`, el periférico y el multiplexor de lectura.

![Diagrama de tiempos de la lectura lw x2, 0(x1) con x1 = 0x0047_0000](documentacion/2.3.2_Lectura_DT.png)

*Diagrama de tiempos de `lw x2, 0(x1)` con `x1` = `0x0047_0000` (sale de `tb_soc_mandos.vcd`).*

Cada lectura dura un ciclo. En el estado EXECUTE el procesador pone la dirección y `rd` = 1; `cs[7]` sube y en el primer flanco el periférico carga `d_out` con `JOY1_DATA`. En WAIT_ALU_OR_MEM el femtoRV32 mantiene `mem_addr`, así que el decodificador sigue eligiendo `chip7_dout` y `mem_rdata` ya trae `0x0701329C`; en el segundo flanco el valor se guarda en `x2`. Por eso no hace falta `mem_rbusy`.

**Sin START, BUSY ni DONE.** La UART de la guía ejecuta operaciones que tardan (enviar un byte), y por eso el procesador necesita START para arrancarlas y BUSY y DONE para saber cuándo terminan. Este periférico no ejecuta operaciones por pedido del procesador: las tramas llegan solas. No hay nada que arrancar, por eso no hay START ni registros de escritura. La lectura responde siempre en un ciclo, haya o no una trama a medias, por eso no hay BUSY. `P1_VALID` y `P2_VALID` cumplen el papel de DONE: dicen que el mando ya está conectado. Si el juego quiere saber si una muestra es nueva, compara la secuencia (`[31:24]`) con la de la lectura anterior.

### 3.3 Diagrama de bloques

> **Estado:** Diagrama agregado; falta revisarlo contra el RTL.

![Diagrama de bloques: del mando a los registros del periférico](documentacion/Dattapath.png)

*Diagrama de bloques: el mando arma la trama y la envía; en la consola la UART la recibe, el desempaquetador la separa y los registros de cada jugador y STATUS la guardan.*

| Bloque (módulo) | Qué hace | Entradas | Salidas |
|---|---|---|---|
| Sincronizador (en `uart_8n1`) | Dos flip-flops sobre la entrada asíncrona | `uart_rx` | `rx_in` |
| Receptor UART (`uart_8n1`, parte RX) | Detecta el inicio, muestrea los 8 bits en su centro y revisa la parada | `rx_in` | `rx_data[7:0]`, `rx_valid`, `rx_frame_err` |
| `desempaquetador` | Busca `0xAA`, guarda los bytes 1 a 6 por posición, acumula el XOR, compara el checksum y publica el jugador; plazo de 1 ms | `rx_data`, `rx_valid`, `rx_frame_err` | `p1_*`, `p2_*`, `p1_nuevo`, `p2_nuevo`, `val_err`, `dir_err` |
| Registros (`perip_mandos.v`) | Arma `JOY1_DATA` y `JOY2_DATA` y guarda las cuatro banderas de STATUS | `p1_*`, `p2_*`, pulsos | `joy1_data`, `joy2_data`, `status` |
| Lectura (`perip_mandos.v`) | Decodifica `addr[3:0]` y carga `d_out` cuando `cs` y `rd` | `cs`, `rd`, `addr` | `d_out` |

La parte TX de `uart_8n1` queda sin usar (sus entradas en 0); la síntesis la elimina.

### 3.4 Diagrama de flujo

> **Estado:** Texto listo; falta el diagrama.

En cada ciclo de `clk` el periférico sigue este orden. Primero atiende una lectura del procesador, si la hay. Después, si llegó un byte completo, decide qué hacer según la parte de la trama en que va; si no llegó, revisa el plazo.

> **[Diagrama pendiente]** Diagrama de flujo de un ciclo de `clk`.

### 3.5 Clasificación del flujo

> **Estado:** Tablas listas; faltan los diagramas.

| Ruta de datos (guarda y transforma valores) | Unidad de control (decide cuándo) |
|---|---|
| Sincronizador `rx_sync[1:0]` | Máquina del receptor IDLE/START/DATA/STOP/ESPERA |
| Contador `r_cnt` y comparadores `= HALF−1`, `= CPB−1` | Máquina del desempaquetador S_DIR/S_VAL/S_CHK |
| Contador `r_idx` y comparador `= 7` | Órdenes de lectura del bus: `cs`, `rd` y `addr[3:0]` |
| Registro de desplazamiento `r_sh` y registro `rx_data` | |
| Latches `jug_l`, `seq_l`, `x_l`, `y_l`, `shield_l`, `punch_l` e índice `idx` | |
| Acumulador `xor_l` y comparadores `= 0xAA`, `= xor_l`, `jug_l = 1/2` | |
| Contador `espera` y comparador `= T_MAX−1` | |
| Registros publicados `p1_*`, `p2_*` y banderas de STATUS | |
| Decodificador de `addr[3:0]`, multiplexor y registro `d_out` | |

Los contadores están en la ruta de datos: son registros que cuentan y entregan condiciones. La unidad de control solo usa esas condiciones para decidir qué transferencia ocurre. El adaptador de bus no necesita máquina de estados, porque cada lectura dura un ciclo.

**Del datapath al control:** `rx_in`, `r_cnt = HALF−1`, `r_cnt = CPB−1`, `r_idx = 7`, `rx_data = 0xAA`, `idx = 6`, `rx_data = xor_l`, `jug_l`, `espera = T_MAX−1`.
**Del control al datapath:** limpiar o incrementar `r_cnt`, `r_idx`, `idx` y `espera`; desplazar `r_sh`; cargar `rx_data`; cargar un latch; limpiar o acumular `xor_l`; publicar J1 o J2; los pulsos `rx_valid`, `rx_frame_err`, `p1_nuevo`, `p2_nuevo` y `val_err`.

> **[Diagrama pendiente]** Unidad de control y ruta de datos, con las órdenes y condiciones de las listas de arriba.

El flujo es síncrono, porque todo cambia en el flanco de subida de `clk`, y dirigido por eventos: la unidad de control espera a que llegue un byte y no depende del procesador. El procesador solo lee los valores que la ruta de datos ya guardó.

### 3.6 Máquinas de estado

> **Estado:** Tablas listas; faltan los diagramas.

El periférico tiene dos máquinas de estados, una dentro de cada módulo. Las dos son de Moore en sus estados y producen pulsos registrados de un ciclo en las transiciones.

**Receptor UART** (`uart_8n1`): cinco estados, codificados en 3 bits.

> **[Diagrama pendiente]** Máquina de estados del receptor UART (tabla siguiente).

| Estado | Pasa a | Condición | Acción |
|---|---|---|---|
| IDLE (0, reset) | START | `rx_in` = 0 | Pone `r_cnt` y `r_idx` en 0 |
| START (1) | DATA | `r_cnt` = `HALF`−1 y `rx_in` = 0 | Cuenta medio bit y confirma el inicio |
| START | IDLE | `r_cnt` = `HALF`−1 y `rx_in` = 1 | Era un pulso falso |
| DATA (2) | STOP | `r_cnt` = `CPB`−1 y `r_idx` = 7 | En cada fin de bit desplaza `rx_in` en `r_sh` |
| STOP (3) | IDLE | `r_cnt` = `CPB`−1 y `rx_in` = 1 | `rx_data` ← `r_sh`, `rx_valid` = 1 |
| STOP | ESPERA | `r_cnt` = `CPB`−1 y `rx_in` = 0 | `rx_frame_err` = 1 |
| ESPERA (4) | IDLE | `rx_in` = 1 | No busca otro inicio mientras la línea esté en 0 |

**Desempaquetador** (`desempaquetador`): tres estados, codificados en 2 bits.

> **[Diagrama pendiente]** Máquina de estados del desempaquetador (tabla siguiente).

| Estado | Pasa a | Condición | Acción |
|---|---|---|---|
| S_DIR (0, reset) | S_VAL | Byte = `0xAA` | `idx` ← 1, `xor_l` ← 0 |
| S_VAL (1) | S_CHK | Byte con `idx` = 6 | Guarda los bytes 1 a 6 por posición y acumula el XOR |
| S_CHK (2) | S_DIR | Llega el byte 7 | Si coincide con `xor_l` y el jugador es 1 o 2, publica |
| S_VAL, S_CHK | S_DIR | `rx_frame_err`, o 1 ms sin bytes | Descarta la trama |

#### ASMD y tabla de transferencias

El ASMD une las máquinas con la ruta de datos: para cada estado dice qué registros cambian y bajo qué condición. Una vuelta por el diagrama es un ciclo de `clk`. Cada fila de la tabla tiene un nombre (R para el receptor, D para el desempaquetador, B para los registros y el bus) que el testbench usa para contar cuántas veces se ejecuta.

> **[Diagrama pendiente]** ASMD del receptor UART (filas R0 a R11).

> **[Diagrama pendiente]** ASMD del desempaquetador (filas D0 a D11).

> **[Diagrama pendiente]** ASM de los registros y la lectura (filas B0 a B9).

| T | Estado | Condición | Transferencias |
|---|---|---|---|
| R0 | Reset | `reset` = 1 | `r_state ← IDLE`, `r_cnt ← 0`, `r_idx ← 0`, `r_sh ← 0`, `rx_data ← 0`, `rx_sync ← 11` |
| R1 | Todos | Cada ciclo | `rx_sync ← {rx_sync[0], uart_rx}`, `rx_valid ← 0`, `rx_frame_err ← 0` |
| R2 | IDLE | — | `r_cnt ← 0`, `r_idx ← 0`; si `rx_in` = 0, estado `← START` |
| R3 | START | `r_cnt` ≠ `HALF`−1 | `r_cnt ← r_cnt + 1` |
| R4 | START | `r_cnt` = `HALF`−1, `rx_in` = 0 | `r_cnt ← 0`, estado `← DATA` |
| R5 | START | `r_cnt` = `HALF`−1, `rx_in` = 1 | `r_cnt ← 0`, estado `← IDLE` |
| R6 | DATA, STOP | `r_cnt` ≠ `CPB`−1 | `r_cnt ← r_cnt + 1` |
| R7 | DATA | `r_cnt` = `CPB`−1, `r_idx` ≠ 7 | `r_cnt ← 0`, `r_sh ← {rx_in, r_sh[7:1]}`, `r_idx ← r_idx + 1` |
| R8 | DATA | `r_cnt` = `CPB`−1, `r_idx` = 7 | `r_cnt ← 0`, `r_sh ← {rx_in, r_sh[7:1]}`, estado `← STOP` |
| R9 | STOP | `r_cnt` = `CPB`−1, `rx_in` = 1 | `r_cnt ← 0`, `rx_data ← r_sh`, `rx_valid ← 1`, estado `← IDLE` |
| R10 | STOP | `r_cnt` = `CPB`−1, `rx_in` = 0 | `r_cnt ← 0`, `rx_frame_err ← 1`, estado `← ESPERA` |
| R11 | ESPERA | `rx_in` = 1 | estado `← IDLE` |
| D0 | Reset | `reset` = 1 | estado `← S_DIR`; latches, `xor_l`, `espera`, `p1_*`, `p2_*` `← 0` |
| D1 | Todos | `rx_frame_err` | estado `← S_DIR`, `espera ← 0` |
| D2 | S_DIR | `rx_valid`, `rx_data` = `0xAA` | `idx ← 1`, `xor_l ← 0`, `espera ← 0`, estado `← S_VAL` |
| D3 | S_DIR | `rx_valid`, `rx_data` ≠ `0xAA` | `espera ← 0` (basura) |
| D4 | S_VAL | `rx_valid`, `idx` ≠ 6 | `latch[idx] ← rx_data`, `xor_l ← xor_l ⊕ rx_data`, `idx ← idx + 1`, `espera ← 0` |
| D5 | S_VAL | `rx_valid`, `idx` = 6 | `punch_l ← rx_data[0]`, `xor_l ← xor_l ⊕ rx_data`, `espera ← 0`, estado `← S_CHK` |
| D6 | S_CHK | `rx_valid`, `rx_data` ≠ `xor_l` | `val_err ← 1`, estado `← S_DIR` |
| D7 | S_CHK | `rx_valid`, `rx_data` = `xor_l`, `jug_l` = 1 | `p1_x ← x_l`, `p1_y ← y_l`, `p1_shield ← shield_l`, `p1_punch ← punch_l`, `p1_seq ← seq_l`, `p1_nuevo ← 1`, estado `← S_DIR` |
| D8 | S_CHK | `rx_valid`, `rx_data` = `xor_l`, `jug_l` = 2 | Igual con `p2_*` y `p2_nuevo ← 1` |
| D9 | S_CHK | `rx_valid`, `rx_data` = `xor_l`, otro jugador | `dir_err ← 1`, estado `← S_DIR` |
| D10 | S_VAL, S_CHK | Sin byte, `espera` ≠ `T_MAX`−1 | `espera ← espera + 1` |
| D11 | S_VAL, S_CHK | Sin byte, `espera` = `T_MAX`−1 | `espera ← 0`, estado `← S_DIR` |
| B0 | Reset | `reset` = 1 | `d_out ← 0`, las cuatro banderas `← 0` |
| B1 | — | `p1_nuevo` | `P1_VALID ← 1` |
| B2 | — | `p2_nuevo` | `P2_VALID ← 1` |
| B3 | — | `rx_frame_err` | `UART_ERROR ← 1` |
| B4 | — | `val_err` | `CHECKSUM_ERROR ← 1` |
| B5 | — | `cs` y `rd`, `addr[3:0]` = 0 | `d_out ← JOY1_DATA` |
| B6 | — | `cs` y `rd`, `addr[3:0]` = 4 | `d_out ← JOY2_DATA` |
| B7 | — | `cs` y `rd`, `addr[3:0]` = 8 | `d_out ← {28'b0, STATUS}` |
| B8 | — | `cs` y `rd`, otro offset | `d_out ← 0` |
| B9 | — | No (`cs` y `rd`) | `d_out` se mantiene (incluye las escrituras, que se ignoran) |

Todo registro que no aparece en una transferencia mantiene su valor. `dir_err` se genera pero no tiene bandera en STATUS: el contrato del G5 define solo cuatro bits.

Tres coincidencias explican por qué el diseño funciona:

1. **La muestra cae en el centro.** R4 llega `HALF` ciclos después de ver el inicio, y R7 y R8, `CPB` ciclos después de la anterior. Así cada muestra queda a medio bit de los bordes, que es el margen de la sección 1.4.
2. **Los cinco campos cambian juntos.** D7 copia X, Y, shield, punch y secuencia en el mismo flanco, desde latches que no cambian mientras se espera el checksum. Una lectura del procesador nunca mezcla dos tramas, sin necesidad de BUSY.
3. **La latencia es fija.** R9 pone `rx_valid` en un flanco; D7 o D8 lo usan en el siguiente y B1 o B2, en el que sigue. Entre la muestra del bit de parada del checksum y `P1_VALID` = 1 pasan exactamente 2 ciclos (74 ns), y la lectura siempre tarda 1 ciclo.

## 4. Etapa de descripción en HDL

### 4.1 Organización de módulos e implementación en Verilog

> **Estado:** Hecho.

Cada bloque de 3.3 está en un módulo, y `peripheral_mandos` los une. Las señales se llaman igual que en las tablas de la sección 3.

| Archivo | Bloque | Contenido |
|---|---|---|
| [`perip_mandos.v`](rtl/perip_mandos.v) | Módulo superior `peripheral_mandos` | Instancia el receptor y el desempaquetador, guarda las banderas de STATUS, arma `JOY1_DATA` y `JOY2_DATA` y carga `d_out` según `addr[3:0]`. Parámetros `CLK_HZ` y `BAUD` |
| [`uart_8n1.v`](rtl/uart_8n1.v) | Sincronizador y receptor UART | Máquina IDLE/START/DATA/STOP/ESPERA, `r_cnt`, `r_idx`, `r_sh`; también tiene un transmisor, que aquí no se usa |
| [`desempaquetador.v`](rtl/desempaquetador.v) | `desempaquetador` | Máquina S_DIR/S_VAL/S_CHK, latches, `xor_l`, plazo `T_MAX_CICLOS` |
| [`placas/tangnano9k/`](rtl/placas/tangnano9k/) | Prueba en placa | `top_mandos_tangnano9k.v` (sin procesador: muestra en los LEDs lo que llega) y `tangnano9k.cst` |
| [`soc/`](rtl/soc/) | Integración | `SOC.v` con `cs[7:0]` y el periférico en `0x0047`, programa de prueba y testbench del SoC |

`uart_8n1.v` y `desempaquetador.v` son de Cesar Jaramillo (`Grupos/G1/UART/Propuesta`), adaptados a la trama de 8 bytes. Usan reset asíncrono activo en bajo (`rst_n`), como en el original; `perip_mandos.v` recibe el reset síncrono activo en alto del SoC y lo invierte una sola vez.

La única diferencia entre placas es el parámetro. En el SoC el periférico se instancia así:

```verilog
peripheral_mandos #(.CLK_HZ(CLK_FREQ), .BAUD(115200)) mandos (   // CLK_FREQ = 27 MHz
    .clk(clk), .reset(!resetn), .d_in(mem_wdata), .cs(cs[7]), .addr(mem_addr),
    .rd(rd), .wr(wr), .d_out(mandos_dout), .uart_rx(RX_MANDOS),
    .joy1_data(), .joy2_data(), .status()
);
```

El testbench que comprueba los criterios de 2.5 está en 5.1.

## 5. Etapa de simulación

### 5.1 Entorno de prueba: testbench, estímulos y observación

> **Estado:** Hecho.

El testbench [`tb_mandos.v`](rtl/tb_mandos.v) maneja el periférico por el bus, igual que el femtoRV32 (`cs` y `rd` un ciclo, `d_out` en el ciclo siguiente), e imita a la ESP32 en la línea serie. Cada caso ejercita transferencias del ASMD (3.6) y comprueba los criterios de 2.5. No hace falta mirar las ondas para saber si funciona: al final imprime `PASA` o `NO PASA`.

```bash
cd Grupos/G1/mandos/rtl
make            # simula con 27 MHz (CPB = 234)
make wave       # abre GTKWave con las señales ya ordenadas (mandos.gtkw)
make mutantes   # mete 5 fallas en copias del RTL; el testbench debe detectarlas
```

| # | Caso | Transferencias | Estímulo | Esperado | Obtenido |
|---|---|---|---|---|---|
| 1 | Reset | R0, D0, B0, B5, B7 | `reset` = 1 y lectura de JOY1 y STATUS | Todo en 0 | Igual |
| 2 | Trama de J1 | R2 a R9, D2, D4, D5, D7, B1 | `AA 01 11 9C 32 01 00 BF` | `JOY1_DATA` = `0x1101329C`, STATUS = 1 | Igual |
| 3 | Trama de J2 | D8, B2, B6 | Seq 200, X +127, Y −127, punch 1 | `JOY2_DATA` = `0xC802817F`, STATUS = 3 | Igual |
| 4 | Basura | D3 | `55 00` antes de la trama | Se ignoran | Igual |
| 5 | `0xAA` en los datos | D4 | X = `0xAA` | Se toma por posición | `JOY1_DATA` = `0x130300AA` |
| 6 | Checksum malo | D6, B4 | Byte 7 = `0x00` | JOY1 no cambia, `CHECKSUM_ERROR` = 1 | Igual, STATUS = `0xB` |
| 7 | Jugador 3 | D9 | Trama con jugador 3 y checksum correcto | Nada cambia | Igual |
| 8 | Trama cortada | D10, D11 | 3 bytes y 1,5 ms de silencio | A 1 ms vuelve a S_DIR; la trama siguiente entra | Igual |
| 9 | Parada en 0 | R10, R11, D1, B3 | Tercer byte con stop = 0 y la línea 3 bits en 0 | Se descarta, `UART_ERROR` = 1 | Igual, STATUS = `0xF` |
| 10 | Pulso falso | R5 | `uart_rx` en 0 durante 1 µs | Se ignora | Igual |
| 11 | Bus | B8, B9 | Lectura de `+0xC` y escritura de `0xDEADBEEF` en `+0x0` | Lee 0; la escritura no cambia nada | Igual |
| 12 | Reloj de la ESP32 | R7, R8 | Bits 2 % más largos y 2 % más cortos | Las dos tramas entran | Igual |
| 13 | Reset a mitad de trama | R0, D0, B0 | `reset` después de 2 bytes | Todo en 0 y la trama siguiente entra | Igual |

Resultado: 299 724 comprobaciones y 0 fallas con 27 MHz. La mayoría son los criterios a a e, que se revisan en cada flanco.

Además, el testbench cuenta cuántas veces se ejecuta cada transferencia del ASMD y falla si alguna queda en cero (27 MHz):

| R0 | R1 | R2 | R3 | R4 | R5 | R6 | R7 | R8 | R9 | R10 | R11 |
|---|---|---|---|---|---|---|---|---|---|---|---|
| 25 | 299 548 | 62 969 | 12 412 | 106 | 1 | 222 282 | 742 | 106 | 105 | 1 | 1 |

| D0 | D1 | D2 | D3 | D4 | D5 | D6 | D7 | D8 | D9 | D10 | D11 |
|---|---|---|---|---|---|---|---|---|---|---|---|
| 25 | 1 | 15 | 2 | 64 | 12 | 1 | 6 | 4 | 1 | 235 617 | 1 |

| B0 | B1 | B2 | B3 | B4 | B5 | B6 | B7 | B8 | B9 |
|---|---|---|---|---|---|---|---|---|---|
| 25 | 6 | 4 | 1 | 1 | 11 | 5 | 6 | 1 | 299 525 |

R0, D0 y B0 cuentan ciclos de reset. R7 es 7 por byte y R8, R9 uno por byte: 106 bytes empezados y 105 con parada correcta.

**El testbench detecta errores reales.** `make mutantes` cambia una línea del RTL en una copia y vuelve a correr el testbench:

| Falla inyectada | Transferencia afectada | Resultado |
|---|---|---|
| M1 No se revisa el checksum | D6 | NO PASA, 5 fallas |
| M2 X e Y intercambiados en `JOY1_DATA` | B5 | NO PASA, 4 fallas |
| M3 Se recibe el MSB primero | R7, R8 | NO PASA, 22 fallas |
| M4 No hay plazo de 1 ms | D11 | NO PASA, 1 falla |
| M5 No se espera la línea en 1 después de una parada en 0 | R11 | NO PASA, 2 fallas |

> **[Diagrama pendiente]** Diagramas de tiempos de los casos 8 (plazo) y 9 (parada en 0).

En el caso 8, `espera` sube desde el último byte y, al llegar a 26 999, la trama se descarta sin publicar (D11). En el caso 9, el tercer byte trae la parada en 0: sale `rx_frame_err` (R10), el receptor pasa a ESPERA hasta que la línea vuelve a 1 (R11), el desempaquetador vuelve a S_DIR (D1) y STATUS pasa de `0xB` a `0xF`.

Para ver estos casos en GTKWave, abre `make wave` y amplía estas ventanas: el caso 2 está entre 20 y 735 µs, el caso 8 entre 4 450 y 6 000 µs y el caso 9 entre 6 980 y 7 260 µs. La vista `mandos.gtkw` agrupa las señales en cuatro bloques: línea serie, receptor, desempaquetador y bus.

### 5.2 Prueba con el procesador

`make soc REPO=<raíz del repo>` copia `projecto/consola` a `rtl/build/`, le pone el `SOC.v` de `rtl/soc/` y simula el SoC completo. El femtoRV32 ejecuta [`mandos_prueba.hex`](rtl/soc/mandos_prueba.hex), 8 instrucciones RV32I escritas a mano que leen `0x0047_0000`, `+4` y `+8` y copian los valores a la RAM. El testbench envía una trama de J1 y otra de J2 por `RX_MANDOS` y revisa la RAM.

| Comprobación | Esperado | Obtenido |
|---|---|---|
| Sin tramas | JOY1 = 0, STATUS = 0 | Igual |
| Después de J1 (seq 7, X −100, Y +50, shield 1) | JOY1 = `0x0701329C`, STATUS = 1 | Igual |
| Después de J2 (seq 200, X +127, Y −127, punch 1) | JOY2 = `0xC802817F`, STATUS = 3 | Igual |

Resultado: `TODO OK (6 pruebas)`. La simulación deja `tb_soc_mandos.vcd` en `rtl/build/consola/`, de donde sale el diagrama de tiempos de la lectura.

## 6. Etapa de implementación

> **Estado:** Pendiente.

Pruebas previstas en la placa:

- Acordar con el G4 el pin de `uart_rx` (hoy 33, que también usa el G4) y cambiar solo la línea `IO_LOC "uart_mandos" 33;` de `tangnano9k.cst`.
- Sintetizar y hacer place & route para la GW1NR-9 con `top_mandos_tangnano9k.v`, y anotar la ocupación y la frecuencia máxima.
- Primera prueba por cable: la ESP32-C3 de la consola enviando tramas fijas por GPIO21 al pin de la FPGA, con GND común, y ver los LEDs (P1_VALID, P2_VALID, shield, punch, X fuera del centro, error).
- Medir con osciloscopio o analizador lógico el ancho de un bit (8,68 µs) en la línea.
- Compilar y cargar `esp32c3_mando.ino` y `esp32c3_consola.ino`, y comprobar que un byte que entra por la UART del mando sale por la de la consola (criterio del issue #21).
- Con los dos mandos, contar tramas por segundo con la secuencia y comprobar que no aparecen `UART_ERROR` ni `CHECKSUM_ERROR`.
- Integrar en el SoC con el juego del G6, a 27 MHz, y anotar la versión del firmware usada.

## 7. Tabla de direcciones

El periférico de mandos ocupa la región `0x0047_xxxx` del SoC. El decodificador `chip_select.v` mira los 16 bits altos de la dirección (`CHIP7ADDR = 16'h0047`) y activa `cs[7]`, que en `SOC.v` es `cs_mandos`. Dentro del periférico, `perip_mandos.v` elige el registro con `addr[3:0]`. Los tres registros son de solo lectura: `wr` y `d_in` no se usan.

| Dirección | Registro | Bits | Contenido | Acceso |
|---|---|---|---|---|
| `0x0047_0000` | `JOY1_DATA` | `[7:0]` | X del jugador 1 (con signo, −127…127) | Lectura |
| | | `[15:8]` | Y del jugador 1 (con signo) | |
| | | `[16]` | Escudo (shield, botón del joystick) | |
| | | `[17]` | Golpe (punch) | |
| | | `[23:18]` | 0 | |
| | | `[31:24]` | N° de envío (seq) | |
| `0x0047_0004` | `JOY2_DATA` | `[31:0]` | Igual que `JOY1_DATA`, para el jugador 2 | Lectura |
| `0x0047_0008` | `STATUS` | `[0]` | `P1_VALID`: llegó una trama buena del jugador 1 | Lectura |
| | | `[1]` | `P2_VALID`: llegó una trama buena del jugador 2 | |
| | | `[2]` | `UART_ERROR`: llegó un byte dañado (stop en 0) | |
| | | `[3]` | `CHECKSUM_ERROR`: el checksum no coincidió | |
| | | `[31:4]` | 0 | |
| Otra dirección `0x0047_xxxx` | — | `[31:0]` | Se lee 0 | Lectura |

Las banderas de `STATUS` quedan en 1 hasta el reset. Ejemplo con el caso 2: `lw` en `0x0047_0000` devuelve `0x1101329C` (n° de envío 0x11, escudo 1, golpe 0, Y = 0x32, X = 0x9C) y `lw` en `0x0047_0008` devuelve `0x1` (`P1_VALID`).

| Dónde se define | Archivo y línea |
|---|---|
| Región `0x0047` → `cs[7]` | `projecto/consola/rtl/chip_select.v`, líneas 31 y 51 |
| `cs_mandos = cs[7]` | `projecto/consola/rtl/SOC.v`, línea 118 |
| Selección por `addr[3:0]` (0x0, 0x4, 0x8) | `Grupos/G1/mandos/rtl/perip_mandos.v`, `case (addr[3:0])` |
| Bits de `JOY1_DATA`, `JOY2_DATA` y `STATUS` | `Grupos/G1/mandos/rtl/perip_mandos.v`, `assign joy1_data`, `joy2_data` y `status` |

## Referencias

[1] P. P. Chu, *FPGA Prototyping by Verilog Examples: Xilinx Spartan-3 Version*. Hoboken, NJ, EE. UU.: Wiley, 2008, cap. 8 (UART) y cap. 6 (FSMD y ASMD).

[2] Maxim Integrated, «Determining Clock Accuracy Requirements for UART Communications», nota de aplicación 2141, 2003.

[3] C. E. Cummings, «Clock Domain Crossing (CDC) Design & Verification Techniques Using SystemVerilog», en *SNUG Boston*, 2008.

[4] Espressif Systems, «ESP-NOW», en *ESP-IDF Programming Guide*. Disponible en: https://docs.espressif.com/projects/esp-idf/en/latest/esp32c3/api-reference/network/esp_now.html

[5] Espressif Systems, *ESP32-C3 Series Datasheet*. Disponible en: https://www.espressif.com/sites/default/files/documentation/esp32-c3_datasheet_en.pdf

[6] B. Levy, «learn-fpga: FemtoRV32». Disponible en: https://github.com/BrunoLevy/learn-fpga

[7] Sipeed, «Tang Nano 9K». Disponible en: https://wiki.sipeed.com/hardware/en/tang/Tang-Nano-9K/Nano-9K.html

[8] Grupo G5, «Periférico: Joystick», `Grupos/G5/joystick/README.md`, repositorio del curso, sección 3.2.3 (formato del paquete).
