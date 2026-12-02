# G1: Comunicación de los mandos

Carpeta del equipo G1 dentro del proyecto **Consola de videojuegos sobre FPGA** (Diseño Digital 1, UNAL). El equipo diseña la **comunicación de los mandos**: el enlace inalámbrico entre los mandos y la consola, y el periférico que recibe las tramas por UART y deja los datos de cada jugador en registros que el procesador lee.

| Integrantes |
|---|
| Juan Felipe Velásquez Jaramillo |
| Cesar Augusto Jaramillo Fino |
| Valentina Giraldo Betancourt GitHub: Isabela1099 |

## Contenido de la carpeta

```
G1/
├── README.md         Este archivo: resumen, decisiones, estado y registro de avances
├── UART/             Historial: Propuesta (código de Cesar) y V1 (primera prueba)
└── mandos/
    ├── README.md     Documentación del periférico, en el orden del flujo de diseño
    ├── rtl/          Verilog, testbench, Makefile, mutantes y configuración de GTKWave
    │   ├── placas/tangnano9k/   módulo superior de prueba y pines
    │   └── soc/                 SOC.v con el periférico en 0x0047 y prueba con el procesador
    ├── firmware/     Driver en C para el femtoRV32 (mandos.h)
    └── esp32/        Programas de las ESP32-C3 del mando y de la consola (ESP-NOW)
```

La carpeta `mandos/` sigue la estructura `cores/<periferico>/` de la plantilla del curso (`template/`), para que la integración en el repositorio general sea directa. La carpeta `esp32/` es la única adición: esos programas corren fuera de la FPGA y no deben mezclarse con el firmware del procesador. `UART/` guarda el historial del equipo (Propuesta y V1); la antigua `V2/` se retiró porque su código quedó en `mandos/` y se puede ver en el historial de git.

## El periférico

| Periférico | Sentido | Funcionamiento general |
|---|---|---|
| Mandos | El procesador **lee** | Cada mando envía por ESP-NOW una trama de 8 bytes (cabecera, jugador, secuencia, X, Y, shield, punch y checksum) unas 30 veces por segundo. La ESP32 de la consola la reenvía por UART a 115 200 baudios, y el periférico la valida y guarda la última muestra de cada jugador en registros que el procesador lee por el bus. |

Es un **periférico mapeado en memoria**: el procesador solo lee direcciones de la región `0x0047`. El mapa de registros es el contrato con el resto de la consola: quien programe el juego solo necesita ese mapa, no el circuito interno. La trama y el mapa son los que acordaron el G5 (joystick) y el G6 (juego).

## Interfaz con el procesador

| Señal | Descripción |
|---|---|
| `clk` | Reloj común del SoC |
| `reset` | Reinicio síncrono, activo en alto |
| `cs` | Selección del periférico (`cs[7]` de `chip_select.v`) |
| `addr[31:0]` | Dirección; se decodifican los 4 bits bajos |
| `rd`, `wr` | Tipo de acceso. Los registros son de solo lectura: `wr` se ignora |
| `d_in[31:0]` | No se usa |
| `d_out[31:0]` | Dato que lee el procesador, registrado: válido el ciclo siguiente a `cs` y `rd` |

| Periférico | Región | Registros |
|---|---|---|
| Mandos | `0x0047` | `JOY1_DATA` (`0x0047_0000`), `JOY2_DATA` (`0x0047_0004`), `STATUS` (`0x0047_0008`) |

## Placas

| Placa | Uso | FPGA | Reloj de la placa |
|---|---|---|---|
| Consola del curso | Destino final | La define el profesor | 27 MHz, el mismo de la Tang Nano 9K |
| Tang Nano 9K | Pruebas del G1 | Gowin GW1NR-9 | 27 MHz |
| ESP32-C3 Super Mini | Mandos y consola (3 en total) | — | — |

Para que el diseño sea portable:

- **El núcleo del periférico** (`rtl/`) no conoce la placa. El reloj y los baudios entran como parámetros (`CLK_HZ`, `BAUD`) y no se usan bloques propios de un fabricante.
- **Lo que depende de la placa** (módulo superior de prueba y pines) va en `rtl/placas/tangnano9k/`. El pin de la UART es una línea del `.cst`.
- **La simulación** no depende de ninguna placa: el testbench usa el mismo reloj de 27 MHz.

## Orden de la documentación

La documentación del periférico sigue el **diseño descendente**: de lo más abstracto a lo más concreto. Cada sección responde una pregunta más precisa que la anterior, así que no se avanza a una sección sin haber cerrado la previa.

## Estado de la documentación

Estados posibles: `Pendiente`, `En progreso`, `Hecho`. Una sección está `Hecho` cuando su contenido está completo en el README del periférico.

| # | Sección | Estado |
|---|---|---|
| 1 | Marco teórico | Pendiente |
| 2 | Fundamento | Pendiente|
| 3.1 | Diagrama de caja negra | Hecho |
| 3.2 | Características de la interfaz | Hecho |
| 3.3 | Diagrama de bloques | Hecho |
| 3.4 | Diagrama de flujo | Pendiente |
| 3.5 | Clasificación del flujo | Pendiente |
| 3.6 | Máquinas de estado, ASMD y tabla de transferencias | Pendiente |
| 4.1 | Organización de módulos e implementación Verilog | Hecho |
| 5.1 | Testbench, estímulos y observación | Hecho |
| 5.2 | Prueba con el procesador | Hecho |
| 6 | Implementación | Pendiente |

## Decisiones del equipo

| Tema | Decisión |
|---|---|
| Trama | La de 8 bytes del G5 y el G6: `0xAA`, jugador, secuencia, X, Y, shield, punch y XOR de los bytes 1 a 6, a 115 200 baudios 8N1. Reemplaza los protocolos anteriores del G1 (texto, pares dirección/valor y 4 bytes). |
| Región | `0x0047` con `JOY1_DATA`, `JOY2_DATA` y `STATUS`, el mismo mapa del G6 en `firmware/hardware.h`. Se dejan de usar `0x0042` y las palabras 42 a 47 de la RAM. |
| Enlace inalámbrico | ESP-NOW por difusión con tres ESP32-C3: dos mandos y la consola. Bluetooth clásico no sirve: la C3 no lo tiene y `BluetoothSerial` conecta un solo mando. |
| RTL | El receptor `uart_8n1` y el `desempaquetador` de Cesar Jaramillo, adaptados a la trama de 8 bytes, más el adaptador `peripheral_mandos`. |
| Reloj | 27 MHz, el oscilador de la Tang Nano 9K, en todo el diseño. Es el único reloj que se usa; entra como `CLK_HZ` = 27 000 000 para que `CPB` y el plazo se calculen solos. |
| Pin de la UART | Hoy el 33 de la Tang Nano 9K, porque el G3 usa del 25 al 29 y el G5 el 28. Se cambia en una línea del `.cst`. |
| Clasificación del flujo | Separación en ruta de datos y unidad de control, con una máquina por módulo. |



## Uso de herramientas de IA

El equipo usa asistentes de IA (Claude) como apoyo para redactar,proponer código para no tener interferencias con los demas equipos.
