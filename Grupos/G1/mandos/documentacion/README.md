# Diagramas de documentación del G1 (mandos)

Diagramas ordenados según las 9 etapas de diseño de la guía (`uart.pdf`). En cada etapa aparecen las imágenes que ya están en esta carpeta; donde todavía no hay ninguna dice **Pendiente**.

| # | Etapa | Estado |
|---|---|---|
| 1 | Diagrama de caja negra | Hecho |
| 2 | Diagrama de bloques | Hecho |
| 3 | Diagramas de tiempos | Hecho (falta el muestreo a mitad de bit, 2.3.3) |
| 4 | Diagrama de flujo | Hecho |
| 5 | Unidad de control y ruta de datos | Pendiente |
| 6 | ASMD | Pendiente |
| 7 | Arquitectura (integración en el SoC) | Hecho |
| 8 | Máquinas de estados (FSM) | Pendiente |
| 9 | Testbench (formas de onda en GTKWave) | Hecho (faltan los casos 8 y 9) |

## 1. Diagrama de caja negra

![Diagrama de caja negra V2](caja%20negra%20digital.png)

## 2. Diagrama de bloques

Versión vigente (V2):

![Diagrama de bloques V2](DIAGRAMA%20DE%20BLOQUES%20V2%20DIGITAL.png)

Versión anterior, del mando a la consola:

![Diagrama de bloques del mando a la consola](Dattapath.png)

## 3. Diagramas de tiempos

**Un byte en el cable (0x11)**

![Diagrama de tiempos de un byte](DIAGRAMA%20DE%20TIEMPOS%20BYTE%20DIGITAL.png)

![Un byte 8N1 en la línea: uart_rx, rx_in, r_sh y rx_valid](2.3.1_Byte_Enviado_DT.png)

**Trama completa (caso 2: AA 01 11 9C 32 01 00 BF)**

![Diagrama de tiempos de la trama completa](TIEMPOS%20COMPLETA%20DIGITAL.png)

![Trama completa del caso 2](2.3.2_Trama_Completa_DT.png)

**Cuando algo sale mal (byte dañado, checksum malo, trama cortada)**

![Diagrama de tiempos de los errores](DIAGRAMA%20DE%20TIEMPOS%20ERRORES%20DIGITAL.png)

**Lectura del procesador (`lw x2, 0(x1)` con `x1` = `0x0047_0000`)**

![Lectura lw del registro JOY1](2.3.2_Lectura_DT.png)

**Muestreo a mitad de bit (2.3.3):** Pendiente.

## 4. Diagrama de flujo

![Diagrama de flujo V2](DIAGRAMA%20DE%20FLUJO%20V2%20DIGITAL.png)

## 5. Unidad de control y ruta de datos

Pendiente.

## 6. ASMD

Pendiente: ASMD del receptor UART, del desempaquetador y de los registros.

## 7. Arquitectura (integración en el SoC)

![Integración del periférico de mandos en el SoC femtoRV32](Bus%20de%20integracion.png)

## 8. Máquinas de estados (FSM)

Pendiente: FSM del receptor UART y del desempaquetador.

## 9. Testbench (formas de onda en GTKWave)

**Un bit dura 234 ciclos (`r_cnt` de 0 a 233)**

![GTKWave: un bit](GTKWAVE%20BIT%20DIGITAL.png)

**Un byte en el cable: 0x11**

![GTKWave: un byte](GTKWAVE%20BYTE%20DIGITAL.png)

**Trama completa (caso 2)**

![GTKWave: trama completa](GTKWAVE%20DIGITAL%20COMPLETA%20DIGITAL.png)

**Final de la trama, ciclo a ciclo**

![GTKWave: final de la trama ciclo a ciclo](GTKWAVE%20TRAMA%20CICLO%20DIGITAL.png)

**Error 1: byte dañado (el bit de stop llega en 0)**

![GTKWave: byte dañado](GTKWAVE%20ERROR%20BYTE.png)

**Error 2: checksum malo (llega 77, debía ser BF)**

![GTKWave: checksum malo](GTKWAVE%20CHEKSUM.png)

**Error 3: trama cortada (AA 01 11 y luego 1 ms sin bytes)**

![GTKWave: trama cortada](GTKWAVE%20ERROR%20FINAL.png)

**Casos 8 (plazo) y 9 (parada en 0) del testbench:** Pendiente.

## Autorías

### Juan Felipe Velásquez Jaramillo
- Diseño UART
- ASMD
- FSM

### Valentina Giraldo Betancourt
- Caja negra
- Características
- Diagrama de flujo
- Integración con el SOC

### Cesar Augusto Jaramillo Fino
- Datapath
- Diseño empaquetador
- Diseño desempaquetador
- Diagrama de tiempos
# Lugar para organizar mejor los diagramas de documentación

## Autorias

### Juan Felipe Velásquez Jaramillo
- Diseño UART
- ASMD
- FSM

### Valentina Giraldo Betancourt
- Caja negra
- Caracterizticas
- Diagrama de flujo
- Integración con el SOC

### Cesar Augusto Jaramillo Fino
- Dattapath
- Diseño empaquetador
- Diseño desempaquetador
- Diagrama de tiempos
