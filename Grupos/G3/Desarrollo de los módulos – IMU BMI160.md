# Desarrollo de los módulos – IMU BMI160

## Índice
- [top.v](#topv)
- [spi_master.v](#spi_masterv)
- [detector_golpe.v](#detector_golpev)
- [periferico_imu_mmio.v](#periferico_imu_mmiov)

> **Nota aclaratoria:** Este documento integra el funcionamiento general de top.v, spi_master.v, detector_golpe.v y periferico_imu_mmio.v (región 0x0044). El análisis detallado de control/datapath, tablas de transferencias (T0–T6) y tiempos de cada bloque se desarrolla de forma complementaria en diseno_spi_master.md y diseno_detector_golpe.md, y se contrasta con los testbenches tb_spi_master_tabla.v y tb_sim_mando.v.
---

## top.v
### Descripción
El archivo `top.v` es el módulo principal del sistema. Conecta la IMU BMI160 con la FPGA
Tang Nano 9K y decide si ocurrió un golpe o giro brusco. Para eso:

1. Configura la IMU por SPI (modo 0): enciende el acelerómetro y el giroscopio.
2. Lee de forma periódica los 6 ejes (gx, gy, gz, ax, ay, az), recorriendo los
   registros `0x0C` a `0x17` con 12 lecturas de un byte.
3. Entrega las muestras al módulo `detector_golpe`, que calcula la energía del
   movimiento y activa `golpe_out` cuando supera el umbral.
4. Envía por UART (115200 baudios) un mensaje con la energía máxima y el estado
   del golpe, con el formato `E:XXXXX GOLPE:x`. Este canal sirve para transmitir
   los datos al ESP32.
5. Enciende los 6 LEDs de la placa mientras hay un golpe, para evidenciar
   visualmente los movimientos en la FPGA.
   
El módulo instancia tres bloques: `spi_master` (comunicación con la IMU),
`uart_tx` (telemetría) y `detector_golpe` (decisión), y los coordina con una
máquina de estados.

### Caja negra
![Caja negra del módulo top](IMU_Probado_FPGA/img/caja_negra_top.png)

| Señal | Dirección | Ancho | Pin | Descripción |
| :--- | :--- | :---: | :---: | :--- |
| `clk` | Entrada | 1 | 52 | Reloj del sistema, 27 MHz |
| `btn_rst` | Entrada | 1 | 4 | Reset asíncrono, activo en bajo |
| `miso` | Entrada | 1 | 27 | Datos de la IMU hacia la FPGA |
| `sclk` | Salida | 1 | 25 | Reloj SPI (~964 kHz) |
| `mosi` | Salida | 1 | 26 | Datos de la FPGA hacia la IMU |
| `cs_n` | Salida | 1 | 28 | Chip select de la IMU, activo en bajo |
| `golpe_out` | Salida | 1 | 29 | 1 durante 150 ms al detectar un golpe, 0 en reposo |
| `uart_tx` | Salida | 1 | 17 | Serial a 115200 baudios hacia el ESP32 |
| `leds[5:0]` | Salida | 6 | 10 a 16 | LEDs de la placa, activos en bajo |


### Diagrama de flujo

```mermaid
flowchart TD
    Inicio([Reset / Inicio]) --> Boot["S_BOOT:<br/>Esperar timer == 1,350,000<br/>Enviar SPI Dummy (0xFF00)"]
    Boot --> Dummy["S_DUMMY:<br/>Esperar spi_done == 1"]
    Dummy --> AccOn["S_ACC_ON:<br/>Enviar comando encender<br/>acelerómetro (0x7E11)"]
    AccOn --> AccWait["S_ACC_WAIT:<br/>Esperar spi_done y luego<br/>retardo de 270,000 ciclos"]
    AccWait --> GyrOn["S_GYR_ON:<br/>Enviar comando encender<br/>giroscopio (0x7E15)"]
    GyrOn --> GyrWait["S_GYR_WAIT:<br/>Esperar spi_done y luego<br/>retardo de 2,430,000 ciclos<br/>reg_idx = 0"]

    %% Bucle principal de lectura
    GyrWait --> ReadReq["S_READ_REQ:<br/>Solicitar lectura SPI del<br/>registro (0x0C + reg_idx)"]
    ReadReq --> ReadWait{"S_READ_WAIT:<br/>¿spi_done == 1?"}
    ReadWait -- No --> ReadWait
    ReadWait -- Sí --> Shift["Desplazar spi_rx en imu_shift"]
    Shift --> CheckIdx{"¿reg_idx == 11?"}
    CheckIdx -- No --> IncIdx["reg_idx = reg_idx + 1"]
    IncIdx --> ReadReq

    CheckIdx -- Sí --> Valid["Activar sample_valid = 1<br/>char_idx = 0<br/>(Actualiza max_energia y detector_golpe)"]

    %% Bucle de envío UART
    Valid --> UartSend{"S_UART_SEND:<br/>¿tx_busy == 0?"}
    UartSend -- No --> UartSend
    UartSend -- Sí --> SendChar["Cargar tx_byte = msg_char<br/>Activar tx_start = 1"]
    SendChar --> UartWait{"S_UART_WAIT:<br/>¿tx_busy == 0 Y tx_start == 0?"}
    UartWait -- No --> UartWait
    UartWait -- Sí --> CheckChar{"¿char_idx == 16?"}
    CheckChar -- No --> IncChar["char_idx = char_idx + 1"]
    IncChar --> UartSend

    CheckChar -- Sí --> ClearMax["Reiniciar max_energia = 0<br/>timer = 0"]
    ClearMax --> LoopWait{"S_LOOP_WAIT:<br/>¿timer == 270,000?<br/>(Muestreo 100 Hz)"}
    LoopWait -- No --> IncTimer["timer = timer + 1"]
    IncTimer --> LoopWait
    LoopWait -- Sí --> ResetLoop["timer = 0<br/>reg_idx = 0"]
    ResetLoop --> ReadReq
```

### Observaciones
- El módulo garantiza los tiempos de arranque exigidos por la hoja de datos del BMI160 antes de iniciar el muestreo. Tras una espera inicial de 50 ms, que equivalen a 1.350.000 ciclos, envía una lectura DUMMY (0xFF00) para despertar la interfaz SPI del sensor, seguida del encendido del acelerómetro (0x7E11, espera 10 ms) y del giroscopio (0x7E15, espera de 90 ms).
- El sensor BMI160 entrega los datos de cada eje en dos registros consecutivos empezando por el byte menos significativo. Al desplazarse dentro de `imu_shift[95:0]`, el módulo invierte los pares de bytes para reconstruir correctamente las palabras de 16 bits con signo (`gx` a `az`).
- Aunque `S_LOOP_WAIT` introduce un retardo fijo de 10 ms entre ciclos, el periodo total de muestre incluye además el tiempo de las 12 transacciones SPI y la transmisión de los 17 caracteres por UART a ~1,47 ms, resultando en una frecuencia real de actualización cercana a los 85,7 Hz. 
 
## spi_master.v
### Descripción
`spi_master.v` es el controlador físico del protocolo SPI en modo 0 (CPOL=0,
CPHA=0). Se encarga de comunicarse con la IMU BMI160 enviando y recibiendo una
trama de 16 bits por cada transacción:

- **Primer byte (bits 15 a 8):** comando. El bit 15 indica lectura (1) o
  escritura (0) y los otros 7 bits son la dirección del registro.
- **Segundo byte (bits 7 a 0):** en una escritura es el dato a escribir; en una
  lectura es un relleno (`00`) mientras la IMU responde por `miso`.

Funcionamiento:

1. En reposo mantiene `cs_n = 1` y `sclk = 0`.
2. Al recibir un pulso en `start`, baja `cs_n`, carga `tx_data` y coloca en
   `mosi` el bit más significativo.
3. Un divisor de reloj genera un tick cada 14 ciclos de `clk`, y en cada tick
   `sclk` cambia de nivel. Esto da un reloj SPI de 27 MHz / 28 ≈ 964 kHz.
4. En cada flanco de subida de `sclk` captura `miso`, pero solo guarda los
   últimos 8 bits, que corresponden a la respuesta de la IMU, en `rx_data`
   (primero el bit más significativo).
5. En cada flanco de bajada de `sclk` desplaza el siguiente bit hacia `mosi`.
6. Al terminar los 16 bits sube `cs_n` y genera un pulso de un ciclo en `done`.
   En ese momento `rx_data` tiene el byte recibido.

Una transacción completa dura 16 × 28 = 448 ciclos de reloj, unos 16,6 µs.

### Caja negra
![Caja negra del módulo spi_master](IMU_Probado_FPGA/img/caja_negra_spi.png)

| Señal | Dirección | Ancho | Descripción |
| :--- | :--- | :---: | :--- |
| `clk` | Entrada | 1 | Reloj del sistema, 27 MHz |
| `rst_n` | Entrada | 1 | Reset asíncrono, activo en bajo |
| `start` | Entrada | 1 | Pulso que inicia una transacción |
| `tx_data` | Entrada | 16 | Trama a enviar: comando (8 bits) + dato (8 bits) |
| `miso` | Entrada | 1 | Datos de la IMU hacia la FPGA (pin 27) |
| `sclk` | Salida | 1 | Reloj SPI, ~964 kHz (pin 25) |
| `mosi` | Salida | 1 | Datos de la FPGA hacia la IMU (pin 26) |
| `cs_n` | Salida | 1 | Chip select, activo en bajo (pin 28) |
| `rx_data` | Salida | 8 | Byte recibido de la IMU, válido cuando `done = 1` |
| `done` | Salida | 1 | Pulso de un ciclo al terminar la transacción |

Los números de pin se asignan en `top.v` y en el archivo `tangnano9k.cst`.

### Diagrama de flujo
![Diagrama de flujo Módulo SPI](IMU_Probado_FPGA/img/diagrama_flujo_spi.png)

### Datapath

```mermaid
flowchart LR
  start[/"start"/] --> FSM
  tx[/"tx_data[15:0]"/] --> SH
  miso[/"miso"/] --> RX
 
  subgraph SPI["spi_master"]
    direction LR
    subgraph CTRL["CONTROL"]
      FSM["FSM<br/>IDLE / LOW / HIGH"]
      OUT["cs_n, sclk, done"]
    end
    subgraph DP["DATAPATH"]
      DIV["clk_cnt 5b<br/>== 13 : tick"]
      SH["shift_tx 16b"]
      BC["bit_cnt 5b<br/>last_bit, rx_window"]
      MUX["mux 16:1"]
      RX["rx_data 8b"]
    end
    FSM -- "load_tx, dec_bit,<br/>sample_rx, div_clear" --> DP
    DP -- "tick, last_bit,<br/>rx_window" --> FSM
    FSM --> OUT
    SH --> MUX
    BC --> MUX
  end
 
  MUX --> mosi[/"mosi"/]
  OUT --> pins[/"sclk, cs_n, done"/]
  RX --> rxd[/"rx_data[7:0]"/]
```
### FSM

```mermaid
stateDiagram-v2
  [*] --> IDLE : rst_n = 0 (T0)
  IDLE --> IDLE : start = 0 (T1)
  IDLE --> LOW : start = 1 / load_tx (T2)
  LOW --> LOW : tick = 0 (T3)
  LOW --> HIGH : tick = 1 / sclk=1, sample_rx (T4)
  HIGH --> HIGH : tick = 0 (T3)
  HIGH --> LOW : tick = 1 y bit_cnt != 0 / sclk=0, dec_bit (T5)
  HIGH --> IDLE : tick = 1 y bit_cnt = 0 / sclk=0, cs_n=1, done=1 (T6)
```

### Observaciones
- El divisor de reloj genera flancos cada 14 ciclos de `clk`, produciendo un `sclk` de 964,28 kHz. En los flancos de subida se muestrea `miso`, y en los de bajada se actualiza `mosi` para garantizar la estabilidad del dato antes del siguiente flanco de captura.
- Aunque la trama SPI es de 16 bits (8 bits de dirección/comando + 8 bits de datos), el registro `tx_data` solo captura los últimos 8 bits, descartando el byte recibido mientras se transmite la dirección del registro.
- El módulo está diseñado exclusivamente para transacciones de 16 bits con `cs_n` controlado automáticamente por hardware durante toda la transferencia (448 ciclos de reloj), simplificando la lógica de control en `top.v`. 

## detector_golpe.v
### Descripción
`detector_golpe.v` decide si hubo un golpe o giro brusco a partir de las
muestras del giroscopio y del acelerómetro. No le importa la dirección del
movimiento, solo su intensidad.

**Cálculo de la energía del movimiento**
Cada vez que llega una muestra nueva (`sample_valid = 1`) calcula:

    energia = |gx| + |gy| + |gz| + |ax - ax_prev| + |ay - ay_prev| + |az - az_prev|

- Del giroscopio usa el valor absoluto de cada eje, porque la velocidad angular
  ya es cero en reposo.
- Del acelerómetro usa el valor absoluto del cambio respecto a la muestra
  anterior. Así la aceleración constante (como la gravedad) se cancela y solo
  se mide la variación.
- El resultado sale por `energia_out` (19 bits), que `top.v` usa para reportar
  la energía máxima por UART.

**Máquina de estados**
| Estado | Salida `golpe_out` | Qué hace |
| :--- | :---: | :--- |
| `ST_LISTO` | 0 | Espera una muestra válida con `energia > UMBRAL_GOLPE`. Al detectarla, sube `golpe_out` y pasa a `ST_PULSO`. |
| `ST_PULSO` | 1 | Mantiene `golpe_out` en alto durante `PULSO_ALTO_CLK` ciclos (150 ms) y pasa a `ST_COOLDOWN`. |
| `ST_COOLDOWN` | 0 | Ignora nuevas detecciones durante `COOLDOWN_CLK` ciclos (100 ms) y vuelve a `ST_LISTO`. |

El pulso largo y el tiempo de enfriamiento actúan como filtro anti-rebote: un
solo golpe físico genera un único pulso, aunque la energía se mantenga alta
varias muestras seguidas.

### Caja negra
![Caja negra del módulo detector_golpe](IMU_Probado_FPGA/img/caja_negra_detector.png)

| Señal | Dirección | Ancho | Descripción |
| :--- | :--- | :---: | :--- |
| `clk` | Entrada | 1 | Reloj del sistema, 27 MHz |
| `rst_n` | Entrada | 1 | Reset asíncrono, activo en bajo |
| `sample_valid` | Entrada | 1 | Pulso que indica que hay una muestra nueva de los 6 ejes |
| `gx`, `gy`, `gz` | Entrada | 16 c/u | Velocidad angular en cada eje, con signo (complemento a 2) |
| `ax`, `ay`, `az` | Entrada | 16 c/u | Aceleración en cada eje, con signo (complemento a 2) |
| `golpe_out` | Salida | 1 | 1 mientras hay un golpe detectado, 0 en reposo |
| `energia_out` | Salida | 19 | Energía del movimiento de la muestra actual |

### Parámetros
| Parámetro | Valor | Equivale a | Función |
| :--- | :---: | :---: | :--- |
| `UMBRAL_GOLPE` | 65000 | - | Energía mínima para considerar un golpe. Subirlo exige golpes más fuertes. |
| `PULSO_ALTO_CLK` | 4 050 000 | 150 ms | Duración de `golpe_out` en alto |
| `COOLDOWN_CLK` | 2 700 000 | 100 ms | Tiempo en que se ignoran nuevas detecciones |

### Diagrama de flujo

```mermaid
flowchart TD
    Inicio([Inicio / Flanco de reloj]) --> Rst{¿rst_n == 0?}
    Rst -- Sí --> Reset["Reiniciar registros:<br/>prev_ax,y,z = 0<br/>golpe_out = 0<br/>st = ST_LISTO<br/>timer = 0"]
    Reset --> Inicio

    Rst -- No --> Val{¿sample_valid == 1?}
    Val -- Sí --> SavePrev["Guardar muestra actual:<br/>prev_ax = ax, prev_ay = ay, prev_az = az"]
    Val -- No --> CaseSt
    SavePrev --> CaseSt

    CaseSt{¿Estado actual st?}

    %% Estado ST_LISTO
    CaseSt -- ST_LISTO --> L1["golpe_out = 0"]
    L1 --> L2{"¿sample_valid == 1 Y<br/>energia_mov > UMBRAL_GOLPE?"}
    L2 -- Sí --> L3["golpe_out = 1<br/>timer = 0<br/>st = ST_PULSO"]
    L2 -- No --> Inicio
    L3 --> Inicio

    %% Estado ST_PULSO
    CaseSt -- ST_PULSO --> P1["golpe_out = 1"]
    P1 --> P2{"¿timer == PULSO_ALTO_CLK?"}
    P2 -- Sí --> P3["golpe_out = 0<br/>timer = 0<br/>st = ST_COOLDOWN"]
    P2 -- No --> P4["timer = timer + 1"]
    P3 --> Inicio
    P4 --> Inicio

    %% Estado ST_COOLDOWN
    CaseSt -- ST_COOLDOWN --> C1["golpe_out = 0"]
    C1 --> C2{"¿timer == COOLDOWN_CLK?"}
    C2 -- Sí --> C3["st = ST_LISTO"]
    C2 -- No --> C4["timer = timer + 1"]
    C3 --> Inicio
    C4 --> Inicio
```

### Clasificación control / datapath

| Elemento | Clase | Función |
|---|---|---|
| `st` (2 bits) | Control | Estado: `ST_LISTO`, `ST_PULSO`, `ST_COOLDOWN` |
| `golpe_out` | Control | Salida registrada del controlador |
| `sample_valid` | Entrada de control | Pulso de muestra nueva |
| Valor absoluto de `gx`, `gy`, `gz` (3 × 16 b) | Datapath | Complemento a 2 si el bit de signo es 1 |
| `prev_ax`, `prev_ay`, `prev_az` (3 × 16 b) | Datapath | Muestra anterior del acelerómetro |
| Restadores `ax - prev_ax`, etc. (3 × 17 b) | Datapath | Cambio de aceleración |
| Valor absoluto de las 3 diferencias (3 × 17 b) | Datapath | Magnitud del cambio |
| Sumador de 6 términos | Datapath | `energia_mov` (19 b) |
| Comparador `energia_mov > UMBRAL_GOLPE` | Datapath | Condición `over_threshold` |
| `timer` (24 b) + incrementador | Datapath | Cuenta ciclos de pulso y de enfriamiento |
| Comparadores `timer == PULSO_ALTO_CLK` y `timer == COOLDOWN_CLK` | Datapath | Condiciones `pulse_end` y `cool_end` |

Órdenes control → datapath: `load_prev` (`sample_valid`), `clear_timer`, `inc_timer`.
Condiciones datapath → control: `over_threshold`, `pulse_end`, `cool_end`.

### Datapath

```mermaid
flowchart LR
  subgraph IN["Entradas"]
    GX[/"gx 16b signed"/]
    GY[/"gy 16b signed"/]
    GZ[/"gz 16b signed"/]
    AX[/"ax 16b signed"/]
    AY[/"ay 16b signed"/]
    AZ[/"az 16b signed"/]
  end

  subgraph GIRO["Giroscopio: magnitud"]
    AGX["abs 16b"]
    AGY["abs 16b"]
    AGZ["abs 16b"]
  end

  subgraph ACC["Acelerómetro: cambio"]
    PAX[("prev_ax 16b")]
    PAY[("prev_ay 16b")]
    PAZ[("prev_az 16b")]
    DX["resta 17b"]
    DY["resta 17b"]
    DZ["resta 17b"]
    ADX["abs 17b"]
    ADY["abs 17b"]
    ADZ["abs 17b"]
  end

  GX --> AGX
  GY --> AGY
  GZ --> AGZ
  AX --> DX
  AY --> DY
  AZ --> DZ
  PAX --> DX
  PAY --> DY
  PAZ --> DZ
  DX --> ADX
  DY --> ADY
  DZ --> ADZ

  AGX --> SUM["Sumador de 6 términos<br/>extendidos a 19b"]
  AGY --> SUM
  AGZ --> SUM
  ADX --> SUM
  ADY --> SUM
  ADZ --> SUM

  SUM --> EN["energia_mov 19b"]
  EN --> OUT_E[/"energia_out 19b"/]
  EN --> CMP{"energia_mov ><br/>UMBRAL_GOLPE"}
  CMP -- "over_threshold" --> CTRL

  AX -. "load_prev" .-> PAX
  AY -. "load_prev" .-> PAY
  AZ -. "load_prev" .-> PAZ

  TMR[("timer 24b")] --> INC["+1"]
  INC --> TMR
  TMR --> C1{"== PULSO_ALTO_CLK"}
  TMR --> C2{"== COOLDOWN_CLK"}
  C1 -- "pulse_end" --> CTRL
  C2 -- "cool_end" --> CTRL

  SV[/"sample_valid"/] --> CTRL["CONTROL<br/>FSM st + golpe_out"]
  CTRL -- "load_prev" --> PAX
  CTRL -- "clear_timer, inc_timer" --> TMR
  CTRL --> GOUT[/"golpe_out"/]
```

Notas del datapath:

- **Anchos:** el máximo teórico es 3 · 32 768 + 3 · 65 535 = 294 909, que cabe en 19 bits (máximo 524 287). No hay desbordamiento.
- **`prev_*` se actualiza con `sample_valid` en cualquier estado.** La energía de la muestra actual usa el `prev` anterior al flanco, porque la carga es no bloqueante. Por eso la resta mide el cambio entre dos muestras consecutivas.
- **Primera muestra tras el reset:** `prev_* = 0`, así que la diferencia es la aceleración absoluta (≈ 16 384 por 1 g). Queda por debajo del umbral (65 000) en reposo, por lo que no genera un golpe falso.

### FSM

```mermaid
stateDiagram-v2
  [*] --> ST_LISTO : rst_n = 0 (T0)
  ST_LISTO --> ST_LISTO : sin muestra o sin exceso (T1)
  ST_LISTO --> ST_PULSO : sample_valid y over_threshold / golpe_out=1, clear_timer (T2)
  ST_PULSO --> ST_PULSO : pulse_end = 0 / inc_timer (T3)
  ST_PULSO --> ST_COOLDOWN : pulse_end = 1 / golpe_out=0, clear_timer (T4)
  ST_COOLDOWN --> ST_COOLDOWN : cool_end = 0 / inc_timer (T5)
  ST_COOLDOWN --> ST_LISTO : cool_end = 1 (T6)
```
### Tabla de transferencias

Transferencia concurrente en cualquier estado: si `sample_valid = 1`, `prev_ax=ax, prev_ay=ay, prev_az=az` (`load_prev`). Lo que no aparece mantiene su valor.

| ID | Estado y condición | Transferencias en el flanco | Próximo estado |
|---|---|---|---|
| T0 | `rst_n = 0` | `prev_*=0, golpe_out=0, timer=0` | ST_LISTO |
| T1 | ST_LISTO, `!(sample_valid ∧ over_threshold)` | `golpe_out=0` | ST_LISTO |
| T2 | ST_LISTO, `sample_valid ∧ over_threshold` | `golpe_out=1, timer=0` | ST_PULSO |
| T3 | ST_PULSO, `timer != PULSO_ALTO_CLK` | `golpe_out=1, timer=timer+1` | ST_PULSO |
| T4 | ST_PULSO, `timer == PULSO_ALTO_CLK` | `golpe_out=0, timer=0` | ST_COOLDOWN |
| T5 | ST_COOLDOWN, `timer != COOLDOWN_CLK` | `golpe_out=0, timer=timer+1` | ST_COOLDOWN |
| T6 | ST_COOLDOWN, `timer == COOLDOWN_CLK` | `golpe_out=0` | ST_LISTO |

### Observaciones
- Al calcular la energía mediante la diferencia absoluta respecto a la muestra anterior para el acelerómetro, se elimina automáticamente el componente constante de la gravedad sin importar la orientación física del sensor, evitando falsos positivos en reposo.
- El cálculo de valor absoluto en complemento a dos se realiza sobre registros extendidos de 17 bits para las restas del acelerómetro evitando el desbordamiento al restar valores extremos de 16 bits con signo. La suma final de los 6 ejes alcanza un máximo teórico de `294.909`, el cual cabe holgadamente en el bus de salida `energía_out` de 19 bits.
- La máquina de estados implementa una ventana de retención seguida de un tiempo muerto. Durante ambos estados se sigue actualizando `prev_ax/y/z` con cada `sample_valid` para mantener la referencia al día, pero se bloquean nuevos disparos, asegurando que un impacto físico o vibración residual genere un único pulso limpio de 250 ms de ciclo total. 

## periferico_imu_mmio.v
### Descripción
`periferico_imu_mmio.v` es la interfaz que permite conectar el sistema de
detección de golpes al procesador RISC-V (FemtoRV) mediante Memory-Mapped I/O
(MMIO). Desde el punto de vista del procesador, el detector pasa a ser un
registro que se lee con una instrucción de carga, como cualquier otro periférico
del SoC.

Funcionamiento:

1. Instancia internamente el módulo `top` (que a su vez contiene `spi_master`,
   `detector_golpe` y `uart_tx`). Le pasa `clk` y `resetn`, y saca hacia afuera
   los pines SPI (`sclk`, `mosi`, `miso`, `cs_n`) y los LEDs.
2. La señal `golpe_out` de `top` se expone como `golpe_pin`, para tener la
   salida digital directa en un pin físico.
3. El procesador lee el estado del golpe con un acceso de lectura al periférico.
   La lectura es síncrona y registrada: cuando `cs = 1` y `rd = 1`, en el
   siguiente flanco de `clk` se actualiza `rdata`.

**Mapa de registros**
| Offset (`addr`) | Acceso | Contenido de `rdata` |
| :---: | :---: | :--- |
| `4'h0` | Lectura | Bit 0 = `golpe_detectado` (1 = golpe activo, 0 = reposo). Bits 31 a 1 en 0. |
| Otros | Lectura | `32'd0` |

El módulo no tiene registros de escritura. Mientras no haya una lectura,
`rdata` conserva el último valor leído.

Decodificador: `cs = (mem_addr[31:16] == 16'h0044)`.
 
```mermaid
flowchart LR
  A["mem_addr[31:16]"] --> D{"== 0x0044 ?"}
  D -- "sí" --> CS["cs = 1"]
  B["mem_addr[5:2]"] --> AD["addr[3:0]"]
  R["mem_rstrb"] --> RD["rd"]
  CS --> P["periferico_imu_mmio"]
  AD --> P
  RD --> P
  P --> RDATA["rdata[31:0]<br/>bit 0 = golpe"]
  RDATA --> MUX["mux de lectura del SoC"]
```
 
Tiempos del handshake de lectura:
 
```mermaid
sequenceDiagram
  participant CPU as femtoRV32
  participant P as periferico_imu_mmio
  Note over CPU,P: Ciclo N
  CPU->>P: cs=1, rd=1, addr=0
  Note over CPU,P: Ciclo N+1
  P-->>CPU: rdata = {31'd0, golpe_detectado}
```
 
`golpe_out` dura 150 ms (4 050 000 ciclos), por lo que el sondeo no pierde el evento.

**Conexión con el bus**
- `cs` es el selector de la región de memoria del periférico. Se genera en el
  decodificador de direcciones del SoC (por ejemplo, `mem_addr[31:16] == 16'h0044`).
- `addr` es el desplazamiento dentro de la región, tomado de `mem_addr[5:2]`.
- `rd` es el pulso de lectura del procesador.

### Caja negra
![Caja negra del módulo periferico_imu_mmio](IMU_Probado_FPGA/img/caja_negra_periferico.png)

| Señal | Dirección | Ancho | Descripción |
| :--- | :--- | :---: | :--- |
| `clk` | Entrada | 1 | Reloj del sistema, 27 MHz |
| `resetn` | Entrada | 1 | Reset asíncrono, activo en bajo |
| `cs` | Entrada | 1 | Selección de la región del periférico en el bus |
| `addr` | Entrada | 4 | Desplazamiento local del registro (`mem_addr[5:2]`) |
| `rd` | Entrada | 1 | Pulso de lectura del procesador |
| `miso` | Entrada | 1 | Datos de la IMU hacia la FPGA |
| `rdata` | Salida | 32 | Dato leído por el procesador (bit 0 = golpe) |
| `sclk` | Salida | 1 | Reloj SPI hacia la IMU |
| `mosi` | Salida | 1 | Datos de la FPGA hacia la IMU |
| `cs_n` | Salida | 1 | Chip select de la IMU, activo en bajo |
| `golpe_pin` | Salida | 1 | Salida digital directa del golpe detectado |
| `leds[5:0]` | Salida | 6 | LEDs de la placa, activos en bajo |

### Diagrama de flujo

```mermaid
flowchart TD
    Inicio([Inicio / Flanco de reloj]) --> Rst{¿resetn == 0?}
    Rst -- Sí --> Clear["rdata = 32'd0"]
    Clear --> Inicio

    Rst -- No --> ReadEn{"¿cs == 1 Y rd == 1?"}
    ReadEn -- No --> Inicio
    ReadEn -- Sí --> CheckAddr{"¿addr == 4'h0?"}

    CheckAddr -- Sí --> OutGolpe["rdata = {31'd0, golpe_detectado}"]
    CheckAddr -- No --> OutZero["rdata = 32'd0"]

    OutGolpe --> Inicio
    OutZero --> Inicio
```

### Observaciones
- Operación autónoma y antirrebote: El hardware inicializa el BMI160 y muestrea de forma autónoma sin sobrecargar al procesador RISC-V; en ST_PULSO y ST_COOLDOWN las muestras nuevas se ignoran para decidir nuevos disparos (aunque prev_* sigue actualizándose con sample_valid), actuando como antirrebote para evitar pulsos múltiples ante un mismo impacto.
- Temporización del pulso y margen de lectura: Como el contador llega hasta PULSO_ALTO_CLK inclusive, golpe_out permanece en alto PULSO_ALTO_CLK + 1 ciclos (≈ 150 ms), dando margen suficiente para leer el estado registrado en el offset 0x0 del periférico sin perder el evento en el bucle principal.
- Integración con top.v, MMIO y simulación: detector_golpe.v recibe las muestras válidas ensambladas en top.v, entrega energia_out para registrar el máximo entre envíos UART y expone golpe_out hacia los LEDs, la salida física y periferico_imu_mmio.v (que responde en el offset 0x0 cuando cs && rd, según la región asignada en el SoC); su comportamiento de umbral, pulso, cooldown y redisparo se comprueba en tb_sim_mando.v (make sim_mando).
