# G5: Sonido y Joystick

Carpeta del equipo G5 dentro del proyecto **Consola de videojuegos sobre FPGA** (Diseño Digital 1, UNAL). El equipo diseña dos partes de la consola: el **joystick** de cada mando, que entrega X e Y para enviarlos a la consola, y el **audio**, un periférico que el procesador escribe.

| Integrantes |
|---|
| Andrés Alejandro González Vargas |
| James Velasquez Boyaca |
| Juan Esteban Castañeda |

## Contenido de la carpeta

```
G5/
├── README.md         Este archivo: resumen, decisiones, estado y registro de avances
├── joystick/
│   ├── README.md     Documentación del periférico, en el orden del flujo de diseño
│   ├── diagramas/    Caja negra, bloques, tiempos, flujo, arquitectura, máquinas de estado y ASMD; en aportes/, la primera propuesta de Juan Esteban Castañeda
│   ├── rtl/          Verilog del mando, testbench, Makefile y prueba en la Tang Nano 9K
│   ├── firmware/     Sin uso: el mando no tiene procesador
│   └── esp32/        Programas de la ESP32: lectura inicial y respuesta a la solicitud
├── audio/
│   ├── README.md     Documentación del periférico, en el orden del flujo de diseño
│   ├── diagramas/    Figuras del README; en aportes/, las primeras figuras de Andrés González
│   ├── rtl/          Verilog, testbench, Makefile y prueba en la Tang Nano 9K
│   └── firmware/     Driver en C para el femtoRV32
├── mando/
│   ├── README.md     Mando completo (joystick, IMU y empaquetador), PCB v1 y pruebas
│   ├── rtl/          Verilog del mando, testbench, Makefile y placas (PCB v1 y protoboard)
│   ├── esp32c3/      Programa de la ESP32-C3 Super Mini del mando
│   ├── esp32/        Respaldos: ESP32 normal sin radio y ESP32 DevKit
│   └── scripts/      Cargar y ver la C3, la DevKit y la Tang desde la terminal
└── integracion/
    ├── README.md     Cómo se unió el mando con la consola, pruebas del 15 de diciembre y autoría
    └── juego_g6/     Parche del juego para jugar con un solo mando
```

Cada periférico sigue la estructura `cores/<periferico>/` de la plantilla del curso (`template/`), para que la integración en el repositorio general sea directa. La carpeta `joystick/esp32/` es la única adición: el programa de la ESP32 corre fuera de la FPGA y no debe mezclarse con el firmware del procesador.

## Los dos periféricos

| Periférico | Sentido | Funcionamiento general |
|---|---|---|
| Joystick | Del mando a la consola | En cada mando inalámbrico, una FPGA le pide la lectura a una ESP32 cada 10 ms, valida el paquete y deja X en `0x42` e Y en `0x43`; de ahí los toma el módulo de comunicaciones del mando. |
| Audio | El procesador **escribe** | El procesador escribe en registros la frecuencia y el volumen del tono, y el periférico lo envía por I2S al amplificador MAX98357A, que maneja el parlante. |

El audio es un **periférico mapeado en memoria**: el procesador solo escribe direcciones de su región, y quien programe el juego solo necesita el mapa de registros, no el circuito interno. El joystick entrega X e Y por dirección con el mismo esquema, pero dentro del mando, que no tiene procesador.

## Interfaz con el procesador

El audio se conecta al bus con estas señales:

| Señal | Descripción |
|---|---|
| `clk` | Reloj común del SoC |
| `rst` | Reinicio síncrono, activo en alto |
| `cs` | Selección del periférico, activa durante un ciclo por acceso |
| `addr[3:0]` | Desplazamiento en bytes dentro de la región del periférico |
| `rd`, `wr` | Tipo de acceso: lectura o escritura |
| `d_in[31:0]` | Dato que escribe el procesador |
| `d_out[31:0]` | Dato que lee el procesador, registrado |
| `ack` | Vale 1 el ciclo siguiente a `cs`: marca el ciclo en que `d_out` es válido |

`ack` no está en el contrato base del curso. El audio lo agrega porque `d_out` es registrado; si el adaptador del SoC ya espera un ciclo en cada lectura, puede dejarlo sin conectar.

El audio ocupa una región del mapa de memoria, y su `cs` sale de `mem_addr[31:16]`:

| Periférico | Región | Registros |
|---|---|---|
| Audio | `0x0043` | `FREQ` (`0x0043_0000`), `VOL` (`0x0043_0004`), `CONTROL` (`0x0043_0008`) |

El joystick no ocupa una región de la consola. En el mando, X queda en `0x42` e Y en `0x43`, 8 bits con signo. Dónde quedan en la consola lo define la recepción de los mandos.

## Placas

El destino final es la consola tipo Game Boy del profesor. La Tang Nano 9K es la placa de prueba del equipo: lo que se diseña en ella debe funcionar en la consola cambiando solo parámetros, pines y el módulo superior.

| Placa | Uso | FPGA | Reloj de la placa |
|---|---|---|---|
| Consola tipo Game Boy del profesor | Destino final | La define el profesor | Entra como parámetro |
| Tang Nano 9K | Pruebas del G5 | Gowin GW1NR-9 | 27 MHz |

Para que el diseño sea portable:

- **El núcleo del periférico** (`rtl/`) no conoce la placa. El reloj y los baudios entran como parámetros, la interfaz es el contrato de bus del curso y no se usan bloques propios de un fabricante.
- **Lo que depende de la placa** (módulo superior de prueba, asignación de pines, generación de reloj) va en una subcarpeta por placa, por ejemplo `rtl/placas/tangnano9k/`.
- **La simulación** no depende de ninguna placa: un periférico que pasa su testbench se comporta igual en todas.

## Orden de la documentación

La documentación de cada periférico sigue el **diseño descendente**: de lo más abstracto a lo más concreto. Cada sección responde una pregunta más precisa que la anterior, así que no se avanza a una sección sin haber cerrado la previa.

## Estado de la documentación

Estados posibles: `Pendiente`, `En progreso`, `Hecho`. Una sección está `Hecho` cuando su contenido está completo en el README del periférico.

| # | Sección | Joystick | Audio |
|---|---|---|---|
| 1 | Marco teórico | Hecho | Hecho |
| 2 | Fundamento | Hecho | Hecho |
| 3.1 | Diagrama de caja negra | Hecho | Hecho |
| 3.2 | Características de la interfaz | Hecho | Hecho |
| 3.3 | Diagrama de bloques | Hecho | Hecho |
| 3.4 | Diagrama de flujo | Hecho | Hecho |
| 3.5 | Clasificación del flujo | Hecho | Hecho |
| 3.6 | Máquinas de estado | Hecho | Hecho |
| 4.1 | Organización de módulos e implementación Verilog | Hecho | Hecho |
| 5.1 | Testbench, estímulos y observación | Hecho | Hecho |
| 6 | Implementación | Hecho | Hecho |

La sección 6 de los dos periféricos tiene síntesis, pines, recursos, testbench de la placa y la prueba física con su video.

La unión del joystick con la IMU y el empaquetador está en [`mando/README.md`](mando/README.md), y la prueba con la consola del 15 de diciembre de 2026, en [`integracion/README.md`](integracion/README.md).

## Decisiones del equipo

| Tema | Decisión |
|---|---|
| Reloj | 27 MHz, el de la Tang Nano 9K. Los dos periféricos lo reciben como parámetro, así que también funcionan con 25 MHz o con el reloj de la consola final. |
| Lugar de trabajo | Directamente en `Grupos/G5`, una carpeta por periférico. |
| Clasificación del flujo | Separación de cada diseño en ruta de datos y unidad de control. |
| Joystick: mandos | Requisito del profesor: dos mandos inalámbricos. En cada mando, la FPGA es la maestra: cada 10 ms le pide la lectura a la ESP32 por UART (115 200 baudios, 8N1) y recibe un paquete de 8 bytes con cabecera `0xAA` y XOR. La IMU llega a la FPGA del mando por SPI. El enlace inalámbrico y la recepción en la consola no son parte del G5. |
| Joystick: datos | X en `0x42` e Y en `0x43`, 8 bits con signo (−127 a 127), escritos juntos cuando se valida un paquete completo. |
| Audio | I2S hacia el amplificador MAX98357A, con tonos de onda cuadrada de frecuencia y volumen programables. |
| Consola final | Se integra cambiando parámetros, pines y el módulo superior; el núcleo de cada periférico no depende de la placa. |

## Convenciones del equipo

- Nombres de carpetas y archivos sin espacios ni tildes: los Makefile y la terminal fallan con ellos.
- Las señales se llaman igual en los diagramas, en el Verilog y en la documentación.
- Cada aporte queda en el registro de avances, con su fecha y su autor.

## Registro de avances y aportes

Esta sección registra los avances, implementaciones, pruebas y aportes del equipo, en orden de fecha.

| Fecha | Integrante(s) | Descripción del aporte | Estado |
|---|---|---|---|
| 2026-11-09 | James Velasquez Boyaca | Joystick · Crear la estructura de carpetas y el README del joystick. (`289c081`) | Hecho |
| 2026-11-10 | Andrés Alejandro González Vargas | Equipo · Crear la tabla del registro de avances. (`56f9db9`) | Hecho |
| 2026-11-12 | Juan Esteban Castañeda | Joystick · Agregar el fundamento inicial del joystick. (`eb45462`) | Hecho |
| 2026-11-12 | Juan Esteban Castañeda | Joystick · Integrar el fundamento en main mediante el PR #5. (`7d829f5`) | Hecho |
| 2026-11-13 | James Velasquez Boyaca | Joystick · Documentar el marco teórico con referencias. (`52b65c8`) | Hecho |
| 2026-11-13 | Andrés Alejandro González Vargas | Audio · Descripción general, marco teórico, fundamento, diagramas de tiempos I2S y mapa de registros. (`f0b0a24`, `6c6aa7f`, `8204757`, `e76eb0e`) | Hecho |
| 2026-11-13 | James Velasquez Boyaca | Audio · Complementar el marco teórico. (`27a8c39`) | Hecho |
| 2026-11-17 | James Velasquez Boyaca | Joystick · Agregar la caja negra y el programa de lectura inicial en ESP32. (`4dd0bf9`) | Hecho |
| 2026-11-17 | James Velasquez Boyaca | Joystick · Retirar la marca «En progreso» del marco teórico. (`b4c2937`) | Hecho |
| 2026-11-17 | Andrés Alejandro González Vargas | Audio · Diagrama de caja negra. (`a64827c`, `b992b32`) | Hecho |
| 2026-11-19 | Juan Esteban Castañeda | Joystick · Documentar la interfaz UART, el paquete y el mapa de registros. (`7d9c9f9`) | Hecho |
| 2026-11-19 | Juan Esteban Castañeda | Joystick · Agregar el diagrama de bloques y describir sus funciones. (`a7ec1e3`) | Hecho |
| 2026-11-19 | Juan Esteban Castañeda | Joystick · Agregar el diagrama de flujo de adquisición y recepción. (`9da7cb4`) | Hecho |
| 2026-11-19 | Juan Esteban Castañeda | Joystick · Eliminar un encabezado duplicado de la interfaz. (`9aeb6ca`) | Hecho |
| 2026-11-19 | Juan Esteban Castañeda | Joystick · Ampliar el fundamento e ilustrar el recorrido de la señal. (`b70bddf`) | Hecho |
| 2026-11-23 | James Velasquez Boyaca | Audio: etapa de diseño (3.1 a 3.6) con ocho figuras; sección 2 ajustada a 512 ciclos por trama. | Hecho |
| 2026-11-23 | James Velasquez Boyaca | Audio: Verilog del periférico (4.1), un módulo por bloque. | Hecho |
| 2026-11-23 | James Velasquez Boyaca | Audio: testbench con 7 casos, Makefile y vista de GTKWave (5.1); pasa con 25 y 27 MHz. | Hecho |
| 2026-11-23 | James Velasquez Boyaca | Joystick · Clasificar el flujo en ruta de datos y unidad de control. (`6431614`) | Hecho |
| 2026-11-23 | James Velasquez Boyaca | Joystick · Documentar las máquinas de estado UART y de paquetes con dos diagramas. (`a84131f`) | Hecho |
| 2026-11-24 | James Velasquez Boyaca | Audio: ASMD dibujado a mano con tabla de transferencias, arquitectura de control y ruta de datos, conexión al SoC, 27 MHz como reloj principal y testbench con cobertura de T0 a T8. | Hecho |
| 2026-11-24 | James Velasquez Boyaca | Audio: la caja negra de Andrés González se redibujó como figura 5 con las señales rd, d_out y ack; su versión original queda en el historial del repositorio. | Hecho |
| 2026-11-24 | James Velasquez Boyaca | Equipo: README al día con el contrato común, las regiones del mapa, las decisiones del equipo y los requisitos de los mandos; fórmulas de audio que GitHub no dibujaba. | Hecho |
| 2026-11-24 | Andrés Alejandro González Vargas | Audio · Revisar el README contra la hoja de datos del MAX98357A: datos del módulo, GAIN, SD y recomendaciones. (`71d9481`, `0af8925`) | Hecho |
| 2026-11-26 | Juan Esteban Castañeda | Joystick · Montaje y conexiones del circuito, con dos figuras. (`f1cf032`) | Hecho |
| 2026-11-27 | James Velasquez Boyaca | Equipo · Issues #20 a #25 con lo que la integración del mando necesita de cada grupo. | Hecho |
| 2026-11-27 | James Velasquez Boyaca | Joystick · Verilog del mando (solicitud, transmisor UART y registros X e Y), testbench con cobertura de 28 transferencias, prueba en la Tang Nano 9K y programa de la ESP32 que responde la solicitud. (`302c405`) | Hecho |
| 2026-11-28 | Juan Esteban Castañeda | Joystick · Video de la prueba en placa. (`a233e93`) | Hecho |
| 2026-11-29 | Andrés Alejandro González Vargas | Audio · Diagrama de bloques del montaje y video de la implementación. (`4fe1932`, `a2fbad1`) | Hecho |
| 2026-11-29 | James Velasquez Boyaca | Audio · Prueba en la Tang Nano 9K (módulo superior, pines, testbench de 11 comprobaciones y síntesis), resultados de la prueba física, driver en C y fórmulas. (`2d52286`) | Hecho |
| 2026-11-29 | James Velasquez Boyaca | Joystick · README de los mandos inalámbricos (secciones 2 a 6): tres figuras a mano, el flujo en draw.io y los resultados de la prueba en placa. (`ba75b6e`) | Hecho |
| 2026-11-29 | James Velasquez Boyaca | Equipo · Registro de avances completo, estado de la documentación y decisiones de los mandos. | Hecho |
| 2026-11-30 | Andrés Alejandro González Vargas | Audio · Etapa de implementación del README actualizada. (`b9d1d1d`) | Hecho |
| 2026-12-01 | James Velasquez Boyaca | Mando · Unión del joystick, la IMU y el empaquetador en `Grupos/G5/mando`, con testbench de 446 comprobaciones y síntesis para la Tang Nano 9K. (`d3c7d18`) | Hecho |
| 2026-12-01 | James Velasquez Boyaca | Mando · Prueba en placa con una ESP32 normal: 100 solicitudes y 100 tramas por segundo, con los ejes de la palanca en la trama. | Hecho |
| 2026-12-02 | Andrés Alejandro González Vargas | Audio · Driver en C documentado (`audio.h`) y casos de borde de los registros en el README (2.4, 3.2 y 6.6). (`c7d95ac`, `a5e0cfe`) | Hecho |
| 2026-12-02 | James Velasquez Boyaca | Mando · Prueba de la ESP32-C3 con la FPGA: responde y reenvía las tramas; faltó mover la palanca y la C3 se calentó. | Hecho |
| 2026-12-06 | James Velasquez Boyaca | Mando · Preparación de la prueba completa: jugador 1 o 2 desde el `Makefile`, diseño en la flash, radio a 8,5 dBm, programa de respaldo para una ESP32 normal y procedimiento con batería. | Hecho |
| 2026-12-07 | James Velasquez Boyaca | Joystick · Diagramas de tiempos del ciclo de 10 ms (trama a los 5 ms y a los 9,5 ms), arquitectura de control y ruta de datos y ASMD del ensamblador, en draw.io con su fuente; figuras renumeradas en el orden del flujo de diseño. | Hecho |
| 2026-12-10 | Andrés Alejandro González Vargas | Audio · Prueba de `audio.h` en el PC (`make prueba`, 23 casos). (`8acd9eb`) | Hecho |
| 2026-12-15 | James Velasquez Boyaca | Mando · PCB v1: botones A y B con antirrebote, LED de la tapa, pines revisados contra el cobre, umbral del golpe en 10 000, prueba del botón B (485 comprobaciones), scripts para la C3 y resultados de la prueba en placa. Se subió desde la cuenta de Andrés (`agonzalezva1`) porque James solo tenía el celular. (`3138545`) | Hecho |
| 2026-12-15 | James Velasquez Boyaca | Integración · Prueba con la consola y presentación: se jugó con el mando del jugador 1 (ejes invertidos); el del jugador 2 no llegó a la pantalla, por una falla en las pistas de su PCB según la prueba. | J2 pendiente |
| 2026-12-15 | James Velasquez Boyaca | Mando · Opciones de ejes invertidos y sin click en la FPGA y en la C3, respaldo con ESP32 DevKit, parche del juego para un solo mando, documentación de la integración y figuras de Juan Esteban y Andrés restauradas con su crédito. | Hecho |

## Uso de herramientas de IA

El equipo usa asistentes de IA (Claude y ChatGPT) como apoyo para redactar, dibujar figuras y proponer código. Cada aporte lo revisa y lo sube un integrante, que responde por su contenido. Algunos commits del 23 de noviembre lo indican con la línea `Co-Authored-By`; desde el 24 de noviembre la declaración queda solo en esta sección.
