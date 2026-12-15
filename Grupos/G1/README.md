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
├── UART/             Historial del equipo (Propuesta, V1 y V2): no se mueve
└── mandos/           VERSIÓN FINAL del periférico
    ├── README.md     Documentación del periférico, en el orden del flujo de diseño
    ├── documentacion/   Diagramas del README (tiempos 2.3.1 y 2.3.2, lectura lw y bloques de 3.3)
    ├── rtl/          Verilog, testbench, Makefile, mutantes y configuración de GTKWave
    │   ├── placas/tangnano9k/   módulo superior de prueba y pines
    │   └── soc/                 SOC.v con el periférico en 0x0047 y prueba con el procesador
    ├── firmware/     Driver en C para el femtoRV32 (mandos.h)
    └── esp32/        Programas de las ESP32-C3 del mando y de la consola (ESP-NOW)
```

La carpeta `mandos/` es la **versión final** del G1 y sigue la estructura `cores/<periferico>/` de la plantilla del curso (`template/`), para que la integración en el repositorio general sea directa. La carpeta `esp32/` es la única adición: esos programas corren fuera de la FPGA y no deben mezclarse con el firmware del procesador. Lo que ya está en `UART/` (Propuesta, V1 y V2) no se mueve: es el historial del equipo y ya no es la versión vigente.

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

Estados posibles: `Pendiente`, `En progreso`, `Hecho`. Una sección está `Hecho` cuando su contenido está completo en el [README del periférico](mandos/README.md). Está `En progreso` cuando el texto y las tablas están listos pero falta el diagrama.

| # | Sección | Mandos (versión final) |
|---|---|---|
| 1 | Marco teórico | Hecho |
| 2 | Fundamento | Hecho (falta el diagrama 2.3.3) |
| 3.1 | Diagrama de caja negra | En progreso |
| 3.2 | Características de la interfaz | Hecho |
| 3.3 | Diagrama de bloques | En progreso |
| 3.4 | Diagrama de flujo | En progreso |
| 3.5 | Clasificación del flujo | En progreso |
| 3.6 | Máquinas de estado, ASMD y tabla de transferencias | En progreso |
| 4.1 | Organización de módulos e implementación Verilog | Hecho |
| 5.1 | Testbench, estímulos y observación | Hecho |
| 5.2 | Prueba con el procesador | Hecho |
| 6 | Implementación | En progreso (integrada en la consola y probada en placa; faltan calibración y mediciones) |

### Pendientes

- **Diagramas.** El README de `mandos/` tiene 12 marcadores `[Diagrama pendiente]`: recorrido del dato, muestreo a mitad de bit (2.3.3), caja negra, conexión al SoC, flujo, control y ruta de datos, las dos máquinas de estados, los tres ASMD y los tiempos de los casos 8 y 9. Ya están los diagramas de tiempo 2.3.1, 2.3.2 y el de la lectura `lw`, y el de bloques de 3.3 (por revisar contra el RTL).
- **Calibración de los joysticks.** Se reportó que requieren calibración por desvío. El juego es robusto ante ese desvío, pero conviene corregirlo en el mando antes de la entrega.
- **Documentar la prueba en placa (sección 6).** La prueba se hizo; falta registrar los valores de `STATUS`, `JOY1` y `JOY2`, la versión cargada en la consola, si se usaron los dos mandos, y las mediciones: ancho del bit en la línea con analizador lógico y tramas por segundo.
- **Pin de `uart_rx`.** En la consola ya es el 28 (`IO_LOC "uart_mandos" 28;`). Falta confirmar que ningún otro grupo lo use en la misma placa: el G5 lo usa en la FPGA de su mando y el G3 en su proyecto, pero esas son placas distintas de la consola.

## Decisiones del equipo

| Tema | Decisión |
|---|---|
| Trama | La de 8 bytes del G5 y el G6: `0xAA`, jugador, secuencia, X, Y, shield, punch y XOR de los bytes 1 a 6, a 115 200 baudios 8N1. Reemplaza los protocolos anteriores del G1 (texto, pares dirección/valor y 4 bytes). |
| Región | `0x0047` con `JOY1_DATA`, `JOY2_DATA` y `STATUS`, el mismo mapa del G6 en `firmware/hardware.h`. Se dejan de usar `0x0042` y las palabras 42 a 47 de la RAM. |
| Enlace inalámbrico | ESP-NOW por difusión con tres ESP32-C3: dos mandos y la consola. Bluetooth clásico no sirve: la C3 no lo tiene y `BluetoothSerial` conecta un solo mando. |
| RTL | El receptor `uart_8n1` y el `desempaquetador` de Cesar Jaramillo, adaptados a la trama de 8 bytes, más el adaptador `peripheral_mandos`. |
| Reloj | 27 MHz, el oscilador de la Tang Nano 9K, en todo el diseño. Es el único reloj que se usa; entra como `CLK_HZ` = 27 000 000 para que `CPB` y el plazo se calculen solos. |
| Pin de la UART | Pin 28 de la Tang Nano 9K en `projecto/consola`. El 33 quedó para la pantalla HUB75 (señal B1). |
| Clasificación del flujo | Separación en ruta de datos y unidad de control, con una máquina por módulo. |

## Registro de avances

| Fecha | Avance |
|---|---|
| 2026-12-14 | Revisión del estado de la documentación. En `mandos/rtl`: `make` da PASA (299 724 comprobaciones, 0 fallas), `make soc` da `TODO OK (6 pruebas)` y `make mutantes` detecta las 5 fallas inyectadas. Esta tabla de estado se igualó con la del README de `mandos/`. |
| 2026-12-09 | Prueba de entradas en la consola hasta jugar, siguiendo el README de `projecto/consola` (Cesar Augusto Jaramillo). Resultado correcto. Los joysticks necesitan calibración; el juego tolera el desvío. Reportado el 2026-12-14. |
| 2026-12-14 | Confirmado que el periférico ya está integrado en `projecto/consola`: `SOC.v` con `cs[7]` y `peripheral_mandos`, pin 28 en `tangnano9k.cst`, `make sim-consola` con el modelo de la ESP32 y el juego del G6. El `SOC.v` de la consola es el que se usa; el de `mandos/rtl/soc/` es una versión reducida para pruebas del periférico. |
| 2026-12-14 | Diagramas de tiempo 2.3.1 (byte), 2.3.2 (trama completa) y de la lectura `lw` agregados en `mandos/documentacion/` y enlazados en el README de `mandos/`. |
| 2026-12-14 | Diagrama de bloques (`Dattapath.png`) agregado en `mandos/documentacion/` y enlazado en la sección 3.3; falta revisarlo contra el RTL. |

## Uso de herramientas de IA

El equipo usa asistentes de IA (Claude) como apoyo para redactar y proponer código, de modo que no haya interferencias con los demás equipos.
