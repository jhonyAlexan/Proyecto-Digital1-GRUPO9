# Periférico: Joystick

Cada jugador tiene un mando inalámbrico. En el mando, una FPGA le pide la lectura a una ESP32, que lee un joystick analógico de dos ejes con botón y responde por UART. La FPGA valida el paquete y deja X e Y en las direcciones `0x42` y `0x43`, de donde las toma el módulo de comunicaciones que las envía a la consola.

> Estado de cada sección: [README del equipo](../README.md).

## 1. Marco teórico

> **Estado:** Hecho.

Esta sección sigue el camino de la información, desde el joystick hasta el procesador: cómo un joystick produce una tensión (1.1), cómo la ESP32 la convierte en un número (1.2), cómo ese número llega a la FPGA por UART (1.3), cómo la FPGA recibe una señal que no está sincronizada con su reloj (1.4) y cómo se entrega el resultado por dirección (1.5). Las cifras tomadas de una fuente llevan su referencia entre corchetes. Lo que calculó o dedujo el equipo se marca como *(cálculo propio)* o *(razonamiento propio)*, y los cálculos se pueden repetir con los datos del texto.

### 1.1 Joystick analógico: el potenciómetro como divisor de tensión

Un potenciómetro es una resistencia con un cursor (*wiper*) que la divide en dos tramos, R1 y R2. Si sus extremos se conectan a una fuente, la tensión en el pin central depende de la posición del cursor y sigue la relación del divisor de tensión [1]:

$$
V_{out} = V_{in}\,\frac{R_2}{R_1 + R_2}
$$

Con el cursor en el centro del recorrido la salida es la mitad de la entrada [1]. En un extremo la salida tiende a cero y, por la misma relación, en el otro tiende a la tensión de alimentación.

Un joystick analógico de pulgar contiene dos potenciómetros, uno por eje. Por ejemplo, el SparkFun Thumb Joystick tiene dos potenciómetros de 10 kΩ (ejes X e Y), un resorte que devuelve la palanca al centro al soltarla y un interruptor que se activa al presionar el cabezal [2]. El joystick entrega así dos tensiones analógicas continuas y un contacto digital.

El centro ideal es la mitad de la alimentación, pero el valor de reposo real de cada eje no se asume: se mide en el módulo que use el equipo.

### 1.2 Conversión analógica a digital en la ESP32

La FPGA y el procesador solo manejan valores digitales, así que las dos tensiones del joystick deben convertirse en números. De eso se encarga el convertidor analógico a digital (ADC) de la ESP32.

**Principio de funcionamiento (aproximaciones sucesivas, SAR).** Al iniciar una conversión, el circuito de muestreo y retención (*sample-and-hold*) congela la tensión de entrada y el DAC interno se fija a la mitad de la escala. Un comparador decide si la entrada está por encima o por debajo de la salida del DAC; el resultado es el bit más significativo y se guarda en el registro de aproximaciones sucesivas (SAR). El DAC pasa entonces a un cuarto o a tres cuartos de la escala, según ese bit, y el comparador decide el bit siguiente [3]. Una conversión de N bits toma N pasos [3].

**Resolución.** El paso de cuantización q es el cambio de tensión de entrada que corresponde a un código de diferencia. Para un rango de entrada V<sub>FS</sub> y un ADC de N bits vale:

$$
q = \frac{V_{FS}}{2^{N}}
$$

La ESP32 integra dos ADC de aproximaciones sucesivas, con 18 canales de medición en total, y sus resultados crudos en modo de lectura simple tienen 12 bits [4]: 4096 niveles, con códigos de 0 a 4095 *(cálculo propio)*. Para un rango ilustrativo de 3,3 V, el paso es de unos 0,81 mV *(cálculo propio)*.

**Rango medible y atenuación.** La ESP32 puede atenuar la entrada para ampliar el rango que mide. La documentación indica que los resultados más exactos se obtienen dentro de un *rango sugerido*, que depende de la atenuación [4]:

| Atenuación | Rango sugerido [4] |
|---|---|
| 0 dB | 100 a 950 mV |
| 2,5 dB | 100 a 1250 mV |
| 6 dB | 150 a 1750 mV |
| 12 dB | 150 a 2450 mV |

Para la máxima exactitud, Espressif recomienda usar las funciones de calibración y medir dentro de esos rangos [4]. El nombre de atenuación 11 dB figura como obsoleto y se comporta igual que 12 dB [4].

**Referencia y calibración.** Por diseño, la tensión de referencia del ADC es de 1100 mV, pero la real puede estar entre 1000 mV y 1200 mV según la ESP32 [4]. Por eso el paso de valor crudo a milivoltios se hace con las funciones de calibración de ESP-IDF [4, 5].

**Ruido y linealidad.** El ADC de la ESP32 puede ser sensible al ruido, con grandes discrepancias entre lecturas. Para minimizarlo, la documentación indica que se puede conectar al pad de entrada un condensador de desacople (por ejemplo, cerámico de 100 nF), y que el multimuestreo mitiga aún más sus efectos [4]. Espressif también reporta, para la ESP32 original, error de no linealidad en el rango alto de tensión y un rango limitado al inicio y al final por el error de offset; con la calibración *Line Fitting* de la ESP32, el error calibrado en su medición fue en general menor que 30 mV, salvo por la pérdida de lecturas en esos extremos [6]. La resolución (el paso q) no es lo mismo que la exactitud.

**ADC1 y ADC2.** La unidad ADC2 también la usa el Wi-Fi, y su uso simultáneo puede bloquear la lectura o hacerla fallar [4, 5]. Si el programa de la ESP32 llegara a usar Wi-Fi, los ejes del joystick deberían leerse en canales de ADC1 *(criterio derivado de [4])*.

**Consecuencia para este diseño** *(cálculo propio, a partir de [4] y de 1.1)*. Como el módulo se alimenta a 3,3 V (3.2.1), el centro del recorrido queda cerca de 1,65 V, dentro de los rangos sugeridos de 6 dB y de 12 dB, pero el tramo por encima de 2450 mV queda fuera incluso del rango sugerido más amplio. Las lecturas cerca de los extremos son las menos exactas, así que los umbrales de dirección deben definirse con los valores de reposo y de extremos medidos en el módulo.

### 1.3 UART: comunicación serie asíncrona

La UART transmite bytes por una sola línea, sin reloj compartido: ambos extremos deben transmitir a la misma velocidad, pactada de antemano, para tener la misma temporización de bit [7]. Cada byte viaja dentro de una trama:

| Elemento de la trama | Nivel | Descripción [7] |
|---|---|---|
| Reposo | Alto | Sin datos, la línea se mantiene en alto |
| Bit de inicio | Bajo | Transición del reposo (alto) a bajo |
| Bits de datos | Según el dato | De 5 a 9 bits (7 u 8 son lo más común), normalmente con el menos significativo primero |
| Paridad | Opcional | Un bit para detectar errores |
| Bit de parada | Alto | Marca el fin de los datos; un segundo bit de parada es posible pero poco común |

La notación 8N1 significa 8 bits de datos, sin paridad (*none*) y un bit de parada; una trama 8N1 ocupa 10 tiempos de bit *(cálculo propio)*. El tiempo de bit es el inverso de la velocidad:

$$
T_{bit} = \frac{1}{\mathrm{baud}}
$$

A 115200 baudios, una de las velocidades comunes [7], resulta:

$$
T_{bit} = \frac{1}{115\,200\ \mathrm{baud}} \approx 8{,}68\ \mu\mathrm{s}
$$

Una trama 8N1 dura entonces unos 86,8 µs *(cálculo propio)*.

**Recepción.** Sin reloj compartido, el receptor detecta el flanco de bajada del bit de inicio y muestrea cada bit en su punto medio [8]. Maxim describe un receptor con un reloj 16 veces mayor que la velocidad de datos: tras el flanco de bajada espera 8 ciclos para llegar al centro del bit de inicio y luego 16 ciclos para cada punto medio siguiente [8].

**Tolerancia de velocidad.** Un desajuste entre las velocidades del emisor y del receptor desplaza el punto de muestreo a lo largo de la trama. Maxim calcula que el desajuste admisible es de ±3,3 % en un caso normal (el bit se puede muestrear dentro del 75 % central de su duración) y de ±2 % en un caso «nasty» (muestreo confiable solo en el 50 % central, como en un enlace largo y capacitivo) [8]. Ese margen se comparte entre transmisor y receptor, en cualquier proporción [8].

**Velocidad a partir del reloj de la FPGA.** Contar N ciclos de reloj por bit genera la temporización:

$$
N = \frac{f_{clk}}{\mathrm{baud}}
$$

Como N debe ser entero, la velocidad real difiere de la pedida. Con el reloj de 27 MHz de la placa de pruebas y 115200 baudios *(cálculo propio)*:

$$
N = \frac{27\,000\,000}{115\,200} = 234{,}375 \;\Rightarrow\; N = 234
$$

$$
\mathrm{baud}_{real} = \frac{27\,000\,000}{234} \approx 115\,385 \qquad e = \frac{115\,385 - 115\,200}{115\,200} \approx +0{,}16\,\%
$$

Un error de +0,16 % es mucho menor que el margen de ±3,3 % de [8]. El reloj y los baudios son parámetros del diseño (ver el [README del equipo](../README.md)), de modo que este cálculo se repite si cambia la placa.

**Qué transporta la UART.** Solo bytes: el significado de cada byte (el formato del paquete) lo define el equipo en 3.2. El documento de la fase de diseño contempla el joystick analógico con ADC simple y, para un mando propio, pide un protocolo simple (UART, I2C o SPI) documentado byte por byte en ambos extremos [9].

**Quién habla primero.** En este diseño la UART va en los dos sentidos, con una línea para cada uno. La FPGA del mando es la maestra: envía un byte de solicitud y la ESP32, la esclava, responde con el paquete. Así el lado que recibe los datos es el que fija el ritmo y el que detecta si la comunicación se cae *(razonamiento propio)*.

### 1.4 Entradas asíncronas: metaestabilidad y sincronizador de dos flip-flops

La línea RX llega desde la ESP32, que genera la señal con su propio reloj: sus flancos pueden aparecer en cualquier instante respecto del reloj de la FPGA. Es un cruce entre dos dominios de reloj, y el registro que captura la señal puede quedar en un estado metaestable: cualquier estado que no es alto ni bajo, sino intermedio, como durante una transición [10]. Cuanto más cerca del punto medio está ese estado, más tarda en resolverse y menos seguro es su valor final [10].

El circuito estándar para recibir un bit de otro dominio es el sincronizador: una cadena de dos (o más) registros, sin lógica entre ellos, con el reloj del receptor. El primero recibe el bit sincronizado con el reloj del emisor y el segundo entrega una versión sincronizada con el reloj del receptor [10]. Una segunda metaestabilidad «es exponencialmente menos probable que la primera» [10]. Sus propiedades, según [10]:

- La latencia es impredecible desde el reloj emisor y va de 1 a 3 ciclos.
- Solo se puede sincronizar un bit a la vez en un mismo cruce de dominios.
- No elimina el problema: es imposible diseñar circuitos libres de metaestabilidad, porque implicarían transiciones de estado instantáneas. El sincronizador solo reduce la probabilidad de falla.

**Aplicación a este diseño.** RX es un solo bit, así que cumple la condición de un bit a la vez. La variación de latencia de 1 a 3 ciclos son 2 ciclos de incertidumbre; con 234 ciclos por bit, eso es el 0,85 % de un tiempo de bit *(cálculo propio)*, pequeño frente a la zona central del bit en la que se puede muestrear con seguridad [8].

### 1.5 Periféricos mapeados en memoria

En un sistema con periféricos mapeados en memoria, el procesador controla el hardware leyendo y escribiendo direcciones: cada periférico ocupa una ventana del mapa de memoria. El manual de RISC-V indica que distintos rangos del espacio de direcciones pueden contener memoria principal o uno o más dispositivos de E/S, y que las lecturas y escrituras a dispositivos de E/S pueden tener efectos secundarios visibles, mientras que los accesos a memoria principal no [11]. El documento de la fase de diseño fija esta arquitectura para la consola: un solo bus de memoria y periféricos mapeados en memoria (MMIO) [9].

En la consola, el decodificador del SoC selecciona el periférico y le entrega un desplazamiento en bytes [12]. El mando no tiene procesador, pero entrega X e Y con el mismo esquema: quien los necesita pone una dirección, pide la lectura y recibe el dato registrado un ciclo después. La sección 3.2.4 fija los tiempos.

**Aplicación al joystick.** Quien lee X e Y solo ve dos direcciones, `0x42` y `0x43`; la recepción por UART y la sincronización ocurren en hardware. Las dos preguntas de diseño que plantea [11] quedan resueltas así *(razonamiento propio)*:

- Leer no tiene efectos secundarios: se puede leer cuantas veces se quiera.
- X e Y se actualizan juntos, en un solo ciclo, cuando se valida un paquete completo, así que siempre son del mismo paquete.

### 1.6 De los conceptos a las decisiones de diseño

| Concepto | Decisión de diseño que condiciona | Se usa en |
|---|---|---|
| 1.1 Divisor de tensión | Alimentación del módulo; valores de reposo y de extremos medidos | 3.2 |
| 1.2 ADC de la ESP32 | Atenuación, calibración y canal de ADC; formato del valor dentro del paquete | 3.2 y programa de la ESP32 (`esp32/`) |
| 1.3 UART | Baudios, divisor del reloj, trama 8N1, muestreo a mitad de bit, solicitud y respuesta | 3.2, 3.3, 3.6 y 4.1 |
| 1.4 Sincronizador | Cómo entra la línea RX a la FPGA | 3.3 y 4.1 |
| 1.5 MMIO | Direcciones de X e Y y coherencia de las lecturas | 3.2 |

## 2. Fundamento

> **Estado:** Hecho.

Cada jugador tiene un mando inalámbrico. Dentro del mando, una FPGA es la **maestra**: cada 10 ms le pide la lectura a una ESP32, que lee el joystick con su ADC y responde por UART con un paquete de 8 bytes. La FPGA comprueba el paquete y guarda X e Y en las direcciones `0x42` y `0x43`, de donde los toma el módulo de comunicaciones que los envía a la consola.

El joystick tiene dos potenciómetros, uno por eje, y un pulsador. Mover la palanca cambia la tensión de cada eje (1.1). La ESP32 convierte esas tensiones en números de 12 bits, de 0 a 4095 (1.2). Para que cada eje viaje en un solo byte, la ESP32 le resta el valor de reposo, medido al encender, y divide entre 16, porque 4096 / 256 = 16:

```math
x = \frac{N - N_0}{16} \qquad -127 \le x \le 127
```

Así el reposo queda en 0, un lado del recorrido es positivo y el otro negativo. El botón se lee como entrada digital.

La FPGA es la que pregunta, y eso tiene tres ventajas *(razonamiento propio)*:

- **Decide el ritmo.** El instante en que la palanca se convierte en número lo fija la solicitud de la FPGA: 100 lecturas por segundo, más de las 60 que necesita un juego.
- **Nunca recibe datos que no espera.** La ESP32 solo habla cuando le preguntan, así que un paquete siempre llega después de una solicitud.
- **Sabe si se perdió la comunicación.** Si pasan 10 solicitudes sin una respuesta válida, baja la señal `comunicacion_ok`.

Dentro de la FPGA, la línea que llega de la ESP32 se sincroniza con el reloj (1.4), el receptor reconstruye cada byte muestreando en el centro de los bits (1.3), el ensamblador junta los 8 bytes y el validador compara el XOR. Solo un paquete completo y correcto actualiza X e Y, y los dos se guardan en el mismo ciclo. Si hay un error, se conservan los últimos valores buenos.

El enlace inalámbrico entre el mando y la consola, y la recepción en la consola, no son parte del G5. Dónde quedan X e Y en la consola lo define la recepción de los mandos, que tampoco es parte del G5.

## 3. Etapa de diseño

### 3.1 Diagrama de caja negra

> **Estado:** Hecho.

![Caja negra del joystick en el mando](diagramas/fig1_caja_negra.jpg)

*Figura 1. Caja negra del joystick en el mando, dibujada a mano. Lo que va hacia la consola sale por el módulo de comunicaciones.*

### 3.2 Características de la interfaz

> **Estado:** Hecho.

La interfaz tiene tres partes: el joystick con la ESP32 (3.2.1), la UART entre la ESP32 y la FPGA (3.2.2 y 3.2.3) y la entrega de X e Y al módulo de comunicaciones (3.2.4 y 3.2.5).

#### 3.2.1 Conexión del joystick con la ESP32

| Señal | Pin ESP32 | Tipo de señal | Función |
|---|---|---|---|
| `VRx` | GPIO34 | Entrada analógica (ADC1) | Posición del eje X |
| `VRy` | GPIO35 | Entrada analógica (ADC1) | Posición del eje Y |
| `SW` | GPIO13 | Entrada digital con pull-up interna | Botón: 0 al presionar |
| `VCC` | 3V3 | Alimentación | El pin del joystick dice +5V, pero se alimenta a 3,3 V para no pasar del rango del ADC |
| `GND` | GND | Referencia | Tierra común |

Los ejes se leen en ADC1, con la atenuación de 12 dB que la ESP32 usa por defecto. El valor de reposo de cada eje se mide al encender, con el promedio de 32 lecturas; por eso la palanca debe estar quieta cuando la ESP32 arranca.

#### 3.2.2 Comunicación UART entre la ESP32 y la FPGA

| Parámetro | Valor |
|---|---|
| Configuración | 8N1: 8 bits de datos, sin paridad, 1 bit de parada |
| Velocidad | 115 200 baudios; 234 ciclos por bit con 27 MHz (error +0,16 %, 1.3) |
| Solicitud | La FPGA envía `?` (`0x3F`) cada 10 ms por su `uart_tx` |
| Respuesta | La ESP32 responde con el paquete de 3.2.3 por su TX2 |
| Nivel lógico | 3,3 V en los dos lados |
| Lecturas por segundo | 100 |

El intercambio completo ocupa menos de un milisegundo de cada período:

```math
T_{solicitud} + T_{paquete} = 10\,T_{bit} + 80\,T_{bit} = 86{,}8\ \mu\mathrm{s} + 694\ \mu\mathrm{s} \approx 0{,}78\ \mathrm{ms}
```

Las dos líneas son independientes, una por sentido, así que la solicitud y el paquete nunca chocan. La línea que entra a la FPGA es asíncrona respecto a su reloj y pasa por el sincronizador de 1.4.

#### 3.2.3 Formato del paquete UART

| Byte | Campo | Descripción |
|---|---|---|
| 0 | Inicio | Valor fijo `0xAA` |
| 1 | Jugador | 1 o 2, según el mando |
| 2 | Secuencia | Número consecutivo del paquete, de 0 a 255 |
| 3 | Eje X | 8 bits con signo, de −127 a 127 |
| 4 | Eje Y | 8 bits con signo, de −127 a 127 |
| 5 | Botón | Bit 0: 1 = presionado |
| 6 | Ataque | Bit 0; reservado, hoy vale 0 |
| 7 | Checksum | XOR de los bytes 1 a 6 |

Ejemplo: jugador 1, secuencia `0x2A`, palanca a la derecha a mitad de recorrido (X = 70 = `0x46`), Y = 0, sin botón:

```math
\mathtt{01} \oplus \mathtt{2A} \oplus \mathtt{46} \oplus \mathtt{00} \oplus \mathtt{00} \oplus \mathtt{00} = \mathtt{6D}
```

El paquete es `AA 01 2A 46 00 00 00 6D`.

#### 3.2.4 Interfaz del mando con el módulo de comunicaciones

| Señal | Dirección | Bits | Función |
|---|---|---:|---|
| `clk` | Entrada | 1 | Reloj, 27 MHz en la Tang Nano 9K |
| `rst` | Entrada | 1 | Reinicio síncrono, activo en alto |
| `uart_rx` | Entrada | 1 | Línea desde el TX2 (GPIO17) de la ESP32 |
| `uart_tx` | Salida | 1 | Línea hacia el RX2 (GPIO16) de la ESP32 |
| `dir[15:0]` | Entrada | 16 | Dirección que se quiere leer |
| `leer` | Entrada | 1 | Pide la lectura durante un ciclo |
| `dato[7:0]` | Salida | 8 | Valor leído, registrado: llega el ciclo siguiente a `leer` |
| `listo` | Salida | 1 | Vale 1 el ciclo siguiente a `leer` |
| `eje_x[7:0]`, `eje_y[7:0]`, `boton` | Salida | 17 | Los últimos valores válidos, para quien prefiera conectarlos directo |
| `nuevo_dato` | Salida | 1 | Pulso de un ciclo cuando llega una muestra válida |
| `comunicacion_ok` | Salida | 1 | 1 mientras la ESP32 responde; 0 tras 10 solicitudes sin respuesta válida |
| `checksum_error` | Salida | 1 | Pulso de un ciclo cuando un paquete llega con el XOR equivocado |

**Tiempo de lectura.** En el ciclo N, el módulo de comunicaciones pone `dir` y `leer` = 1. En el flanco que inicia N+1, el mando captura el valor en `dato` y pone `listo` = 1. Leer no tiene efectos secundarios: se puede leer cuantas veces se quiera.

#### 3.2.5 Direcciones de los datos

| Dirección | Dato | Formato |
|---|---|---|
| `0x0042` | Eje X | 8 bits con signo |
| `0x0043` | Eje Y | 8 bits con signo |
| Cualquier otra | Nada | Se lee 0, con la misma latencia |

X e Y se escriben juntos, en el ciclo en que se valida el byte 7, así que dos lecturas seguidas nunca mezclan datos de paquetes distintos. Las direcciones son parámetros (`DIR_X` y `DIR_Y`) de `joystick_registros_xy`.

#### 3.2.6 Pines y niveles eléctricos

En el montaje probado, la ESP32 alimenta el joystick a 3,3 V. El eje X (VRx) se conecta al GPIO34, el eje Y (VRy) al GPIO35 y el botón (SW) al GPIO13. Al presionar el botón, la ESP32 lee un 0.

La ESP32 y la Tang Nano 9K se comunican por UART:

- Cable 6: la ESP32 envía el paquete de 8 bytes desde el GPIO17 (TX2) al pin 28 de la Tang Nano.
- Cable 7: la Tang Nano envía la solicitud `?` desde el pin 29 al GPIO16 (RX2) de la ESP32.
- Cable 8: conecta el GND de ambas placas para que compartan la misma referencia de tierra.

La Tang Nano 9K utiliza un reloj de 27 MHz en el pin 52. Los pines 28 y 29 están en el banco 2, que trabaja a 3,3 V como la ESP32, así que van directo, sin divisor.

**Diagrama del montaje**

![Montaje del joystick con la ESP32 y la Tang Nano 9K](diagramas/montaje_joystick.jpeg)

**Tabla de conexiones y función de los LED**

![Tabla de los ocho cables y función de los seis LED](diagramas/conexiones_joystick.jpeg)

#### 3.2.7 Criterios de comprobación

| # | Criterio | Dónde se comprueba |
|---|---|---|
| 1 | La FPGA envía `?` cada período | 5.1, caso 2; en la placa, el monitor serie de la ESP32 |
| 2 | X e Y llegan a `0x42` y `0x43` y otra dirección se lee 0 | 5.1, casos 1 y 3 |
| 3 | Un paquete con XOR equivocado no cambia X ni Y | 5.1, caso 4 |
| 4 | Ruido en la línea, error de trama, paquete incompleto o jugador inválido no cambian X ni Y | 5.1, caso 6 |
| 5 | `comunicacion_ok` baja si la ESP32 se calla y vuelve sola | 5.1, casos 5 y 7; en la placa, el LED 5 |
| 6 | X e Y responden a la palanca y el botón al pulsador | 6.4, en la placa |

### 3.3 Diagrama de bloques

> **Estado:** Hecho.

![Bloques del joystick en el mando](diagramas/fig2_bloques.jpg)

*Figura 2. Bloques de `joystick_mando`, dibujados a mano. En el Verilog, el sincronizador es un submódulo del receptor.*

La primera propuesta de bloques, de flujo y de fundamento, hecha por Juan Esteban Castañeda, está en [`diagramas/aportes`](diagramas/aportes).

| Bloque | Función |
|---|---|
| Solicitud | Cuenta 270 000 ciclos (10 ms a 27 MHz) y pide enviar `?`. Lleva la cuenta de solicitudes sin respuesta y maneja `comunicacion_ok` |
| Transmisor UART | Envía un byte 8N1 por `uart_tx`, con 234 ciclos por bit |
| Sincronizador | Pasa `uart_rx` por dos flip-flops antes de usarla (1.4) |
| Receptor UART | Detecta el bit de inicio, muestrea cada bit en su centro y entrega `rx_data` con un pulso en `rx_valid`, o `rx_frame_err` si el bit de parada vale 0 |
| Ensamblador | Busca `0xAA`, guarda los campos 1 a 6 y acumula su XOR; descarta un paquete si pasa 1 ms sin bytes |
| Validador | Compara el XOR y el jugador; da `cargar_p1` o `cargar_p2`, o `checksum_error` |
| Registros X e Y | Guarda X, Y y el botón en el mismo ciclo y los entrega por dirección |

#### Diagrama de tiempos

En el mando, la FPGA usa un solo cable hacia la ESP32-C3 para dos cosas: la solicitud `?` de este periférico y la trama de 8 bytes del empaquetador. `mando.v` une las dos salidas con un AND (`uart_tx = tx_solicitud & tx_tramas`), porque las dos reposan en 1; si salen al mismo tiempo, los bits se mezclan. Por eso `ventana_tramas.v` da el pulso `disparo` 5 ms (`RETARDO_TRAMA`) después de que empieza cada `?`, y con ese pulso sale la trama.

Un byte 8N1 lleva 10 bits: inicio, 8 de datos y parada. A 115 200 baudios dura:

```math
T_{byte} = \frac{10}{115\,200\ \mathrm{bit/s}} \approx 0{,}087\ \mathrm{ms}
```

La respuesta de la ESP32-C3 y la trama tienen 8 bytes cada una:

```math
T_{8} = 8 \cdot T_{byte} \approx 0{,}694\ \mathrm{ms}
```

![Ciclo de 10 ms del mando](diagramas/fig3_tiempos.jpg)

*Figura 3. Un ciclo de 10 ms con la trama a los 5 ms. La respuesta empieza 20 µs después del `?`, como en el banco de prueba (5.1). Cada `//` salta un tramo en el que no cambia nada. Archivo fuente: [`fig3_tiempos.drawio`](diagramas/fig3_tiempos.drawio).*

La trama no puede tocar ningún `?`: tiene que empezar después de que termina uno y acabar antes de que empiece el siguiente.

```math
0{,}087\ \mathrm{ms} < t_{trama} < 10 - 0{,}694 = 9{,}306\ \mathrm{ms}
```

5 ms es la mitad del período: deja 4,9 ms libres antes de la trama y 4,3 ms después, así que aguanta corrimientos grandes hacia los dos lados. Además, a los 5 ms ya llegó la respuesta (a los 0,80 ms), así que la trama lleva la X y la Y de ese mismo ciclo.

![La trama a los 9,5 ms](diagramas/fig4_choque.jpg)

*Figura 4. Lo mismo si la trama saliera a los 9,5 ms. El tiempo 0 es el primer `?` después del reset. Archivo fuente: [`fig4_choque.drawio`](diagramas/fig4_choque.drawio).*

A los 9,5 ms, la trama terminaría después de que empieza el siguiente `?`:

```math
9{,}5 + 0{,}694 = 10{,}194\ \mathrm{ms} > 10\ \mathrm{ms}
```

El `?` (de 10,000 a 10,087 ms) cae encima de los bytes 5 y 6 de la trama (botón y golpe, contando la cabecera `0xAA` como byte 0). La ESP32-C3 va leyendo la trama y no ve un `?` aparte, así que no responde. En este caso los ceros del `?` caen sobre bits que en esos dos bytes ya valen 0, porque botón y golpe solo usan el bit 0: la trama llega completa, pero la solicitud se pierde. Como pasa en todos los ciclos, X e Y se quedan con el último valor, los `?` de 10 a 100 ms quedan sin respuesta y a los 110 ms `comunicacion_ok` baja (T2 con `sin_respuesta` = 10).

### 3.4 Diagrama de flujo

> **Estado:** Hecho.

![Flujo de la FPGA del mando y de la ESP32](diagramas/fig5_flujo.jpg)

*Figura 5. Flujo de la FPGA del mando y de la ESP32. La FPGA hace dos tareas a la vez: pedir cada 10 ms y recibir cada byte. El funcionamiento es continuo y no tiene fin. Archivo fuente: [`fig5_flujo.drawio`](diagramas/fig5_flujo.drawio).*

El ensamblador tiene además un tiempo máximo entre bytes de 1 ms: si un paquete se corta, lo descarta y vuelve a buscar `0xAA`, sin tocar X ni Y.

### 3.5 Clasificación del flujo

> **Estado:** Hecho.

| Bloque | Ruta de datos | Unidad de control |
|---|---|---|
| Solicitud | Contador de 10 ms y contador de solicitudes sin respuesta | Decide cuándo pedir el envío y cuándo bajar o subir `comunicacion_ok` |
| Transmisor | Registro del byte y contador de ciclos por bit | Estados REPOSO, INICIO, DATOS y PARADA: decide qué bit sale |
| Receptor | Sincronizador, contador de ciclos e índice de bit; registro `muestra` | Estados REPOSO, INICIO, DATOS, PARADA y RECUPERAR: decide cuándo muestrear y si el byte es válido |
| Ensamblador y validador | Registros de los campos, XOR acumulado y contador de espera | Estados BUSCAR, CAMPOS y CHECKSUM; el validador decide si se carga la muestra |
| Registros X e Y | Registros `eje_x`, `eje_y` y `boton`; multiplexor de lectura | `cargar` habilita la escritura y `leer` la lectura |

El reinicio síncrono `rst`, activo en alto, tiene prioridad en todos los bloques.

![Unidad de control y ruta de datos de joystick_mando](diagramas/fig6_arquitectura.jpg)

*Figura 6. Arquitectura de `joystick_mando`: la tabla anterior, dibujada. Arriba, la unidad de control; abajo, la ruta de datos. Las flechas que bajan llevan las órdenes (las transferencias de la tabla de 3.6) y las que suben, las condiciones. Archivo fuente: [`fig6_arquitectura.drawio`](diagramas/fig6_arquitectura.drawio).*

La solicitud no tiene estados con nombre: su control son las comparaciones `cuenta` = P − 1 y `sin_respuesta` = 10. Los registros X e Y tampoco tienen máquina: `cargar` habilita la escritura y `leer`, la lectura. `nuevo_dato` es `cargar_p1` o `cargar_p2` del validador: le avisa a la solicitud que llegó una respuesta válida y es el `cargar` de los registros.

### 3.6 Máquinas de estado

> **Estado:** Hecho.

Las máquinas cambian de estado en el flanco de subida de `clk` y usan los valores de antes del flanco.

#### Transmisor UART

![Máquina de estados del transmisor UART](diagramas/fig7_fsm_transmisor.jpg)

*Figura 7. Transmisor UART, dibujado a mano. Mientras `cuenta` ≠ 0 solo descuenta: cada bit dura 234 ciclos.*

#### Receptor UART 8N1

![Transiciones del receptor UART](diagramas/joystick_fsm_uart.svg)

**REPOSO** espera que la entrada sincronizada baje. **INICIO** confirma el nivel bajo a medio bit. **DATOS** captura los ocho bits, del menos al más significativo, separados por un período de bit. **PARADA** muestrea un período después del bit 7. Si la línea está alta, publica `rx_data[7:0]` y activa `rx_valid` durante un ciclo. Si está baja, activa `rx_frame_err` durante un ciclo. **RECUPERAR** espera el retorno a nivel alto.

#### Ensamblador de paquetes

![Transiciones del ensamblador de paquetes](diagramas/joystick_fsm_paquete.svg)

**BUSCAR** acepta la cabecera `0xAA` cuando `rx_valid` está activo, pone el índice en 1 y el XOR en cero. **CAMPOS** guarda los bytes 1 a 6 y acumula su XOR; un `0xAA` en esos campos se procesa como dato. **CHECKSUM** compara el byte 7 con el XOR acumulado y vuelve a **BUSCAR**. Un `rx_frame_err` en cualquier estado, o 1 ms sin bytes con un paquete abierto, también devuelve a **BUSCAR**. El ASMD, con las acciones de cada camino, está al final de esta sección (Figura 8).

#### Tabla de transferencias

Las condiciones usan `P` = `PERIODO_CICLOS` (270 000 en la placa) y `CB` = `CICLOS_BIT` (234). La columna T es la que cuenta el testbench (5.1).

| T | Bloque | Condición | Transferencias |
|---|---|---|---|
| T0 | Todos | `rst` = 1 | Estados a REPOSO o BUSCAR; contadores a 0; `uart_tx` ← 1; `comunicacion_ok` ← 0; X, Y y botón ← 0 |
| T1 | Solicitud | `cuenta` ≠ P − 1 | `cuenta` ← `cuenta` + 1 |
| T2 | Solicitud | `cuenta` = P − 1 | `cuenta` ← 0; `tx_start` ← 1 si el transmisor está libre; `sin_respuesta` ← `sin_respuesta` + 1, o `comunicacion_ok` ← 0 si ya llegó a 10 |
| T3 | Solicitud | `nuevo_dato` | `sin_respuesta` ← 0; `comunicacion_ok` ← 1 |
| T4 | Transmisor | REPOSO y `tx_start` | `dato` ← `tx_data`; `uart_tx` ← 0; `cuenta` ← CB − 1; estado ← INICIO |
| T5 | Transmisor | Fuera de REPOSO y `cuenta` ≠ 0 | `cuenta` ← `cuenta` − 1 |
| T6 | Transmisor | INICIO y `cuenta` = 0 | `uart_tx` ← `dato[0]`; `indice` ← 0; estado ← DATOS |
| T7 | Transmisor | DATOS, `cuenta` = 0, `indice` ≠ 7 | `uart_tx` ← `dato[indice + 1]`; `indice` ← `indice` + 1 |
| T8 | Transmisor | DATOS, `cuenta` = 0, `indice` = 7 | `uart_tx` ← 1; estado ← PARADA |
| T9 | Transmisor | PARADA y `cuenta` = 0 | estado ← REPOSO |
| T10 | Receptor | `cuenta` ≠ 0 | `cuenta` ← `cuenta` − 1 |
| T11 | Receptor | REPOSO y `rx_sync` = 0 | `cuenta` ← CB/2 − 1; estado ← INICIO |
| T12 | Receptor | INICIO y `rx_sync` = 0 | `indice` ← 0; `cuenta` ← CB − 1; estado ← DATOS |
| T13 | Receptor | INICIO y `rx_sync` = 1 | estado ← REPOSO (era ruido) |
| T14 | Receptor | DATOS e `indice` ≠ 7 | `muestra[indice]` ← `rx_sync`; `cuenta` ← CB − 1; `indice` ← `indice` + 1 |
| T15 | Receptor | DATOS e `indice` = 7 | `muestra[7]` ← `rx_sync`; `cuenta` ← CB − 1; estado ← PARADA |
| T16 | Receptor | PARADA y `rx_sync` = 1 | `rx_data` ← `muestra`; `rx_valid` ← 1; estado ← REPOSO |
| T17 | Receptor | PARADA y `rx_sync` = 0 | `rx_frame_err` ← 1; estado ← RECUPERAR |
| T18 | Receptor | RECUPERAR y `rx_sync` = 1 | estado ← REPOSO |
| T19 | Ensamblador | `rx_frame_err` | estado ← BUSCAR; `espera` ← 0 |
| T20 | Ensamblador | `rx_valid`, BUSCAR y byte = `0xAA` | `indice` ← 1; XOR ← 0; estado ← CAMPOS |
| T21 | Ensamblador | `rx_valid` y CAMPOS | campo[`indice`] ← byte; XOR ← XOR ⊕ byte; `indice` ← `indice` + 1; con `indice` = 6, estado ← CHECKSUM |
| T22 | Ensamblador | `rx_valid`, CHECKSUM, XOR correcto, jugador 1 o 2 | `cargar_p1` o `cargar_p2` = 1; estado ← BUSCAR |
| T23 | Ensamblador | `rx_valid`, CHECKSUM, XOR incorrecto | `checksum_error` = 1; estado ← BUSCAR |
| T24 | Ensamblador | Sin `rx_valid`, fuera de BUSCAR, `espera` = 1 ms | estado ← BUSCAR (paquete incompleto) |
| T25 | Ensamblador | `rx_valid`, CHECKSUM, XOR correcto, otro jugador | estado ← BUSCAR, sin cargar |
| T26 | Registros | `cargar` | `eje_x` ← byte 3; `eje_y` ← byte 4; `boton` ← byte 5 |
| T27 | Registros | `leer` | `dato` ← X, Y o 0 según `dir`; `listo` ← 1 |

#### ASMD del ensamblador

![ASMD del ensamblador de paquetes](diagramas/fig8_asmd_ensamblador.jpg)

*Figura 8. ASMD del ensamblador. Cada acción lleva la fila de la tabla que la describe (T19 a T25). Archivo fuente: [`fig8_asmd_ensamblador.drawio`](diagramas/fig8_asmd_ensamblador.drawio).*

- Rectángulo: estado; dura un ciclo de reloj.
- Rombo: decisión; la salida 1 es "sí".
- Recuadro redondeado: acción que pasa solo por ese camino.
- Óvalo: estado al que pasa en el siguiente flanco.
- `←` cambia un registro en el flanco; `=` es una salida que vale 1 solo en ese ciclo. `cargar_p1`, `cargar_p2` y `checksum_error` salen del validador, sin registro.

Los rombos siguen la prioridad del Verilog: primero `rx_frame_err`, luego `rx_valid` y al final la espera. `espera` = 1 ms quiere decir que `espera` llegó a `T_MAX_CICLOS` − 1 = 26 999. Los recuadros sin número no tienen fila propia en la tabla: `espera` ← 0 lo hace cualquier byte válido (en el Verilog va antes del `case`, así que pasa en los tres estados; en CAMPOS va dentro de T21), y `espera` ← `espera` + 1 es la cuenta de cada ciclo sin bytes fuera de BUSCAR, que termina en T24 cuando llega a 1 ms.

## 4. Etapa de descripción en HDL

### 4.1 Organización de módulos e implementación en Verilog

> **Estado:** Hecho.

Cada bloque de la figura 2 es un módulo, y `joystick_mando` los une. Todos son síncronos, con reset síncrono activo en alto, y las señales se llaman igual que en la sección 3.

| Archivo | Bloque | Contenido |
|---|---|---|
| [`joystick_mando.v`](rtl/joystick_mando.v) | Módulo superior | Conecta los bloques; parámetros `CLK_HZ`, `BAUD`, `PERIODO_CICLOS`, `DIR_X` y `DIR_Y` |
| [`joystick_solicitud.v`](rtl/joystick_solicitud.v) | Solicitud | Temporizador de 10 ms, byte `0x3F` y `comunicacion_ok` |
| [`joystick_uart_tx.v`](rtl/joystick_uart_tx.v) | Transmisor UART | Máquina REPOSO, INICIO, DATOS y PARADA |
| [`joystick_rx_sync.v`](rtl/joystick_rx_sync.v) | Sincronizador | Dos flip-flops |
| [`joystick_uart_rx.v`](rtl/joystick_uart_rx.v) | Receptor UART | Máquina de cinco estados, muestreo a mitad de bit |
| [`joystick_ensamblador.v`](rtl/joystick_ensamblador.v) | Ensamblador | Campos, XOR acumulado y espera máxima de 1 ms (`T_MAX_CICLOS`) |
| [`joystick_validador.v`](rtl/joystick_validador.v) | Validador | Combinacional: cabecera, XOR y jugador |
| [`joystick_registros_xy.v`](rtl/joystick_registros_xy.v) | Registros X e Y | X en `DIR_X`, Y en `DIR_Y`; lectura registrada |

Con otro reloj o con el HC-05 a 9600 baudios solo cambian los parámetros:

```verilog
joystick_mando #(.CLK_HZ(27_000_000), .BAUD(115_200)) mando (
    .clk(clk), .rst(rst), .uart_rx(uart_rx), .uart_tx(uart_tx),
    .dir(dir), .leer(leer), .dato(dato), .listo(listo),
    .eje_x(eje_x), .eje_y(eje_y), .boton(boton), .nuevo_dato(nuevo_dato),
    .comunicacion_ok(comunicacion_ok), .checksum_error(checksum_error)
);
```

El programa de la ESP32 está en [`esp32/respuesta_solicitud/respuesta_solicitud.ino`](esp32/respuesta_solicitud/respuesta_solicitud.ino): espera `?` por UART2 (GPIO16 y GPIO17), lee el ADC, escala y responde con el paquete. [`esp32/lectura_inicial/`](esp32/lectura_inicial/) es la primera prueba del ADC, que solo imprime las lecturas.

## 5. Etapa de simulación

### 5.1 Entorno de prueba: testbench, estímulos y observación

> **Estado:** Hecho.

El testbench [`tb_joystick_mando.v`](rtl/tb_joystick_mando.v) prueba `joystick_mando` con un modelo de la ESP32 escrito en Verilog: espera cada `?` y responde con un paquete. Para que la simulación sea corta, el período de solicitud baja a 2 ms. Al final imprime `PASA` o `NO PASA`.

```bash
cd Grupos/G5/joystick/rtl
make          # simula e imprime PASA o NO PASA
make wave     # abre las formas de onda en GTKWave
```

| # | Caso | Transferencias | Estímulo | Esperado | Obtenido |
|---|---|---|---|---|---|
| 1 | Pedir y guardar | T1 a T18, T20 a T22, T26, T27 | La ESP32 responde X = `0x46` (+70), Y = `0xF6` (−10) | `0x42` = `0x46`, `0x43` = `0xF6`, otra dirección = 0, `listo` un ciclo después; `comunicacion_ok` = 1 | Igual |
| 2 | Período | T2 | Dos solicitudes seguidas | Separadas 2 ms | Igual |
| 3 | Valores nuevos | T26 | X = −127, Y = +127 y botón | Los registros cambian | Igual |
| 4 | XOR equivocado | T23 | Paquete con el checksum invertido | X no cambia y `checksum_error` se activa | Igual |
| 5 | ESP32 callada | T2 | 12 solicitudes sin respuesta | `comunicacion_ok` = 0 y X conserva el último valor | Igual |
| 6 | Errores en la línea | T13, T17, T18, T19, T24, T25 | Pulso de 2 µs, byte con parada en 0, paquete cortado tras 3 bytes y paquete del jugador 3 | X e Y no cambian | Igual |
| 7 | Recuperación | T3 | La ESP32 vuelve a responder | `comunicacion_ok` = 1 y X toma el valor nuevo | Igual |

El testbench cuenta cuántas veces se ejecuta cada transferencia de 3.6 y falla si alguna queda en cero. Resultado: 54 comprobaciones bien y 0 fallas (26 de comportamiento y 28 de cobertura).

| T0 | T1 | T2 | T3 | T4 | T5 | T6 | T7 | T8 | T9 | T10 | T11 | T12 | T13 |
|---|---|---|---|---|---|---|---|---|---|---|---|---|---|
| 4 | 1 001 210 | 18 | 4 | 18 | 41 940 | 18 | 126 | 18 | 18 | 115 192 | 53 | 52 | 1 |

| T14 | T15 | T16 | T17 | T18 | T19 | T20 | T21 | T22 | T23 | T24 | T25 | T26 | T27 |
|---|---|---|---|---|---|---|---|---|---|---|---|---|---|
| 364 | 52 | 51 | 1 | 1 | 1 | 7 | 38 | 4 | 1 | 1 | 1 | 4 | 10 |

T0 cuenta ciclos de reset, y T1, T5 y T10 cuentan ciclos de espera. Las demás cuentan eventos: 18 solicitudes (T2, T4), 52 bytes recibidos (T15), 7 cabeceras (T20) y 4 paquetes válidos (T22).

Para verlo en GTKWave, abre `make wave` y busca, en este orden: `fpga_tx` con la solicitud, `esp_tx` con el paquete, `dut.u_rx.rx_sync`, `dut.rx_valid`, `dut.u_ensamblador.estado`, `nuevo_dato`, `eje_x` y `eje_y`.

## 6. Etapa de implementación

> **Estado:** Hecho. El diseño para la placa está comprobado en simulación, en síntesis y en la placa (6.4 y 6.5).

### 6.1 Prueba en la Tang Nano 9K

El módulo superior [`top_joystick_tangnano9k.v`](rtl/placas/tangnano9k/top_joystick_tangnano9k.v) contiene a `joystick_mando`, genera el reset (16 ciclos al encender y mientras S1 está presionado) y muestra lo recibido en los LEDs de la placa. Así se prueba sin el módulo de comunicaciones.

| LED | Se enciende cuando |
|---|---|
| 0 | X > +32 |
| 1 | X < −32 |
| 2 | Y > +32 |
| 3 | Y < −32 |
| 4 | El botón está presionado |
| 5 | Hay comunicación con la ESP32 (`comunicacion_ok`) |

### 6.2 Pines

| Señal | Pin de la Tang Nano 9K | Conecta con | Nivel |
|---|---|---|---|
| `uart_rx` | 28 | GPIO17 (TX2) de la ESP32 | LVCMOS33, con pull-up |
| `uart_tx` | 29 | GPIO16 (RX2) de la ESP32 | LVCMOS33 |
| `clk` | 52 | Reloj de 27 MHz de la placa | LVCMOS33 |
| `btn_s1` | 4 | Botón S1 (reset) | LVCMOS18 |
| `led[5:0]` | 10, 11, 13, 14, 15, 16 | LEDs de la placa | LVCMOS18 |

Las restricciones están en [`tangnano9k.cst`](rtl/placas/tangnano9k/tangnano9k.cst). La pull-up de `uart_rx` deja la línea en reposo si el cable se suelta.

### 6.3 Síntesis y carga

El flujo es el mismo del laboratorio del curso: yosys (`synth_gowin`), nextpnr-himbaechel para la GW1NR-LV9QN88PC6/I5, gowin_pack y openFPGALoader. El programa de la ESP32 se carga con el IDE de Arduino.

```bash
cd Grupos/G5/joystick/rtl
make syn         # síntesis, ubicación y ruteo: build/tangnano9k.fs
make recursos    # recursos usados y frecuencia máxima
make config      # carga en la FPGA (se borra al desconectarla)
```

| Recurso | Usado | Disponible |
|---|---|---|
| Pines (IOB) | 10 | 276 |
| LUT4 | 307 | 8640 |
| ALU | 106 | 6480 |
| Flip-flops (DFF) | 157 | 6480 |
| Frecuencia máxima | 119,23 MHz | se requieren 27 MHz: PASS |

### 6.4 Prueba en la placa

| Comprobación | Esperado | Resultado |
|---|---|---|
| Solicitudes | El monitor serie de la ESP32 imprime «Solicitud n» cada medio segundo: 50 solicitudes de 10 ms | Comprobado el 24 de noviembre: la cuenta avanza de 50 en 50 y vuelve a 0 después de 255 |
| Reposo | Con la palanca quieta, X e Y cerca de 0 | Comprobado: X e Y entre 0 y 1 |
| Comunicación de vuelta | LED 5 encendido | Comprobado en el video (6.5) |
| Ejes | LEDs 0 a 3 al mover la palanca; X e Y hasta ±127 en el monitor | Comprobado en el video: los LEDs siguen la palanca y coinciden con el monitor serie |
| Botón | LED 4 al presionar | Comprobado en el video |
| Falla y recuperación | Al soltar el cable del pin 29, el LED 5 se apaga en unos 100 ms; al reconectarlo vuelve | Comprobado en el video: se conservan los últimos valores y la comunicación vuelve al reconectar |

### 6.5 Video de la prueba

En el video mostramos el montaje del joystick y explicamos cómo llega la posición de la palanca a la FPGA del mando. Cada 10 ms, la Tang Nano 9K solicita una lectura a la ESP32. La ESP32 responde por UART con un paquete de 8 bytes y la FPGA verifica el paquete antes de guardar X en la dirección 42 e Y en la 43.

Luego mostramos la simulación en Verilog y el resultado de las 54 comprobaciones, incluido el descarte de un paquete con un XOR incorrecto. En la prueba en placa comparamos las lecturas del monitor serie con la respuesta de los LED al mover la palanca y presionar el botón. También desconectamos el cable de solicitud para comprobar que se conservan los últimos valores válidos y que la comunicación se recupera al reconectarlo.

Al final presentamos los recursos utilizados en la FPGA y la frecuencia máxima reportada para el diseño.

[Ver el video del montaje, la simulación y las pruebas del joystick](https://youtu.be/qnD0AJXxR3o)

## Referencias

[1] SparkFun Electronics, «Voltage Dividers», SparkFun Learn. Disponible en: https://learn.sparkfun.com/tutorials/voltage-dividers (consultado el 12 de noviembre de 2026).

[2] SparkFun Electronics, «Thumb Joystick» (SKU COM-09032). Disponible en: https://www.sparkfun.com/thumb-joystick.html (consultado el 12 de noviembre de 2026).

[3] W. Kester, «ADC Architectures II: Successive Approximation ADCs», Analog Devices, tutorial MT-021. Copia consultada en: https://web.eng.fiu.edu/watsonh/eel4730/Appendix/MT-021.pdf (consultado el 12 de noviembre de 2026).

[4] Espressif Systems, «Analog to Digital Converter (ADC)», ESP-IDF Programming Guide v4.4.7, ESP32. Disponible en: https://docs.espressif.com/projects/esp-idf/en/v4.4.7/esp32/api-reference/peripherals/adc.html (consultado el 12 de noviembre de 2026).

[5] Espressif Systems, «Analog to Digital Converter (ADC) Oneshot Mode Driver», ESP-IDF Programming Guide v5.3.2, ESP32. Disponible en: https://docs.espressif.com/projects/esp-idf/en/v5.3.2/esp32/api-reference/peripherals/adc_oneshot.html (consultado el 12 de noviembre de 2026).

[6] Espressif Systems, «Comparing ADC Performance of Espressif SoCs», Espressif Developer Portal, 26 de agosto de 2025. Disponible en: https://developer.espressif.com/blog/2025/08/adc-performance/ (consultado el 12 de noviembre de 2026).

[7] Rohde & Schwarz, «Understanding UART». Disponible en: https://www.rohde-schwarz.com/us/_254524.html (consultado el 12 de noviembre de 2026).

[8] Maxim Integrated (hoy parte de Analog Devices), «Determining Clock Accuracy Requirements for UART Communications», 7 de agosto de 2003. Disponible en: https://www.analog.com/en/resources/technical-articles/determining-clock-accuracy-requirements-for-uart-communications.html (consultado el 12 de noviembre de 2026).

[9] Documento de la fase de diseño del curso, «Fase de Diseño. Proyecto: Consola de Videojuegos en FPGA»: apartados «1.2 Núcleo de procesador», «1.4 Entradas (controles)» y «Entregable E: Selección y justificación de periféricos» (subsección «Entradas»).

[10] C. E. LaForest, «A Primer on Clock Domain Crossing (CDC) Theory», FPGA Design Elements, fpgacpu.ca (sin fecha visible). Disponible en: https://fpgacpu.ca/fpga/cdc.html (consultado el 12 de noviembre de 2026).

[11] RISC-V International, «The RISC-V Instruction Set Manual», volumen de instrucciones base no privilegiadas, capítulo «Introduction», sección «Memory». Copia del repositorio del manual consultada en: https://mirror.iscas.ac.cn/riscv-toolchains/git/riscv/riscv-isa-manual.git/tree/src/intro.adoc (consultado el 12 de noviembre de 2026).

[12] Plantilla del curso, `template/diagramas/README.md`, sección «Flujo de una operación de firmware sobre un periférico».
