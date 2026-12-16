# Figuras de Juan Esteban Castañeda

Juan Esteban Castañeda (usuario `jcastanedacr`) hizo estas tres figuras para el README del joystick el 19 de noviembre de 2026. Muestran la primera propuesta del periférico, cuando la ESP32 enviaba cada 33,3 ms por su cuenta y los datos quedaban en los registros `JOY1_DATA`, `JOY2_DATA` y `STATUS`.

El 29 de noviembre el diseño cambió: la FPGA del mando pasó a pedir la lectura cada 10 ms. Con ese cambio, las figuras se reemplazaron por las de la etapa de diseño actual y salieron del repositorio (commit `ba75b6e`). Aquí vuelven, sin cambios, con su crédito.

| Archivo | Qué muestra | Commit original | La versión actual |
|---|---|---|---|
| [`joystick_diagrama_bloques.svg`](joystick_diagrama_bloques.svg) | Bloques de la propuesta: joystick y ESP32 fuera de la FPGA; sincronizador, receptor UART, ensamblador, validador, registros e interfaz con el femtoRV32 dentro | `a7ec1e3` | Figura 2 del README |
| [`joystick_diagrama_flujo.svg`](joystick_diagrama_flujo.svg) | Flujo de la ESP32 que envía y de la FPGA que recibe y valida el paquete, con los símbolos de ISO 5807 | `9da7cb4` | Figura 5 del README |
| [`joystick_fundamento_funcionamiento.svg`](joystick_fundamento_funcionamiento.svg) | Principio de funcionamiento en 10 pasos, del movimiento de la palanca al control del videojuego | `b70bddf` | Sección 2 del README |

Juan Esteban también escribió el primer fundamento del joystick y las características de la interfaz, y subió las fotos del montaje (`montaje_joystick.jpeg`, `conexiones_joystick.jpeg`) y el video de la prueba en placa, que siguen en el README del joystick.
