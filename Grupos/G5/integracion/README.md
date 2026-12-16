# Integración del G5: del mando a la consola

James Velásquez unió en el mando el trabajo de varios grupos y lo probó con la consola el 15 de diciembre de 2026, el día de la presentación. Aquí está qué se unió, qué hubo que corregir para que funcionara y qué quedó probado. El detalle técnico está en el [README del mando](../mando/README.md).

## 1. El camino de un dato

1. La **ESP32-C3** del mando lee la palanca con su ADC cada vez que la FPGA se lo pide (cada 10 ms).
2. La **FPGA del mando** valida ese paquete, le suma la IMU y los botones, y arma la trama de 8 bytes con el número de jugador.
3. La misma C3 reenvía la trama por radio (ESP-NOW) a la **C3 de la consola**.
4. La C3 de la consola se la pasa a la **FPGA de la consola** por el pin 28, donde queda en los registros `JOY1`, `JOY2` y `STATUS`.
5. El **juego**, que corre en el femtoRV32, lee esos registros y dibuja en la **pantalla HUB75**. El sonido sale por el **periférico de audio del G5** (región `0x0043`): el juego incluye su driver, `Grupos/G5/audio/firmware/audio.h`.

## 2. Qué se unió y qué se corrigió

| Parte | Grupo | Qué hubo que hacer para que funcionara | Dónde está |
|---|---|---|---|
| Joystick | G5 | Nada: se usa desde su carpeta, sin copiarlo | [`../joystick/rtl/`](../joystick/rtl/) |
| Empaquetador y UART | G1 | La solicitud «?» y la trama salen por el mismo cable hacia la C3 y podían chocar. Se agregó la entrada `disparo` para que la trama salga 5 ms después de cada solicitud | [`../mando/rtl/g1/`](../mando/rtl/g1/), [`ventana_tramas.v`](../mando/rtl/ventana_tramas.v) |
| IMU | G3 | Vivía dentro de una prueba con UART hacia el PC y LEDs. Se pasó a un módulo propio, `imu_golpe.v`. En la PCB solo detectaba golpes muy fuertes, así que el umbral bajó de 65 000 a 10 000 | [`imu_golpe.v`](../mando/rtl/imu_golpe.v), [`mando.v`](../mando/rtl/mando.v) |
| Pines y reset | G1, G3 y G5 | El pin 28 pasó a ser el CS de la IMU y la entrada desde la C3 se movió al 30. El joystick reinicia con 1 y los módulos copiados con 0: `mando.v` hace la conversión | [`mando.v`](../mando/rtl/mando.v) y archivos `.cst` |
| Programa de la C3 del mando | G1 | La C3 se calentaba transmitiendo a toda potencia: la radio quedó a 8,5 dBm. Se agregaron las opciones de ejes invertidos y sin click | [`../mando/esp32c3/`](../mando/esp32c3/) |
| PCB v1 | G5 | Botones A (golpe) y B (escudo) con antirrebote, LED de la tapa y pines revisados contra el cobre de la PCB | [`../mando/rtl/placas/pcb_v1/`](../mando/rtl/placas/pcb_v1/) |
| Ejes y click en la prueba | G5 | La palanca quedó montada al revés y una C3 nueva leía el click siempre oprimido. Se agregaron las dos opciones, en la FPGA y en la C3 | Sección 8.5 del README del mando |
| Pantalla de la consola | G4 | El código no cambió. El bus del panel llegó con cables sueltos: los cables 4 y 16, que son tierra en el conector HUB75, se conectaron a GND | Cableado |
| Recepción en la consola | G1 | El código no cambió. Se comprobó con el monitor de la C3 de la consola y con `STATUS` y `JOY1` en la FPGA | Sección 8.3 del README del mando |
| Juego | G6 | Solo arrancaba con los dos mandos conectados. Un parche lo deja arrancar con uno y volver al menú con S2 o con B y A. La carpeta del G6 no se modificó | [`juego_g6/`](juego_g6/) |
| Respaldo de la C3 | G5 | Varias C3 dejaron de aparecer por USB. Se preparó el mismo programa para una ESP32 DevKit y un script que la distingue de la Tang al cargarla | Sección 8.6 del README del mando |

## 3. Qué quedó probado el 15 de diciembre

**En la mañana, en la mesa de trabajo, con el mando 1:**
- Más de 54 000 tramas sin descartes ni fallos.
- La palanca de punta a punta (X de −126 a 127 e Y de −127 a 126) y los botones A y B.
- El LED de la tapa, el golpe de la IMU y la batería.
- La llegada a la consola: `STATUS` = 1 y `JOY1` siguiendo la palanca.

**En la presentación:**
- Se jugó con el mando del jugador 1, con los ejes invertidos.
- El mando del jugador 2 no llegó a la pantalla. Su FPGA recibía los datos de la palanca, pero las tramas no aparecieron en la consola. Según la prueba, la falla está en las pistas de la PCB del mando 2.

Las tablas completas están en la sección 8.3 del [README del mando](../mando/README.md).

## 4. Qué falta

- Medir la continuidad de las pistas de la PCB del mando 2 y repetir la prueba de los dos mandos al tiempo.
- Revisar por qué la C3 nueva leía el click siempre oprimido y por qué varias C3 dejaron de aparecer por USB.
- Que el G6 decida si integra el parche del juego.

## 5. Autoría

- La integración descrita aquí es aporte de James Velásquez. El uso de IA está declarado en el [README del equipo](../README.md#uso-de-herramientas-de-ia).
- El commit `3138545` del 15 de diciembre (PCB v1 y resultados de la prueba) aparece en git a nombre de `agonzalezva1` (Andrés González) porque se subió desde su cuenta mientras James solo tenía el celular. El trabajo de ese commit es de James.
- Los aportes de cada integrante del G5 están en el registro de avances del [README del equipo](../README.md#registro-de-avances-y-aportes). Las figuras de Juan Esteban Castañeda y de Andrés González que salieron del repositorio al rehacer las de diseño volvieron, con su crédito, a [`../joystick/diagramas/aportes/`](../joystick/diagramas/aportes/) y [`../audio/diagramas/aportes/`](../audio/diagramas/aportes/).
