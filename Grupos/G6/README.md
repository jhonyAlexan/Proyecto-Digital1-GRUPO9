# G6: Arquitectura del juego

La consola tiene dos juegos para 2 jugadores y un menú para elegir:

- PELEA: una pelea 1 contra 1 parecida a Smash. Partimos de una beta que el grupo ya tenía (Smash 8-bit) y la pasamos a C para que corra en la FPGA.
- TRON: motos de luz. Cada moto deja una estela y pierde la que choque.

Integrantes: Juan Esteban Salazar Cabra, Juan Diego Vega Ramírez y Andrés Camilo Bermúdez Molina.

## Contenido de la carpeta

```
G6/
├── README.md
├── diagramas/    diagramas de flujo (draw.io y PNG)
├── firmware/     código en C del juego y su Makefile
├── pruebas/      programa para probar entradas y salidas en la FPGA
└── web/          beta para probar el juego en el navegador
```

## 1. Marco teórico

Estos son los conceptos que usamos para hacer el juego:

- Periféricos mapeados en memoria: el procesador se comunica con los mandos, la pantalla y el sonido leyendo y escribiendo direcciones de memoria, igual que en el ejemplo `femtoriscv` del curso.
- femtoRV32 Quark (RV32I): este procesador no tiene instrucciones para multiplicar ni dividir. Por eso en el código usamos desplazamientos, por ejemplo `y << 6` en vez de `y * 64`.
- Bucle de juego: el programa repite lo mismo 60 veces por segundo (leer, actualizar, dibujar) y espera a que se cumpla el tiempo de cada cuadro, así el juego siempre va a la misma velocidad ([Game Loop](https://gameprogrammingpatterns.com/game-loop.html)).
- Máquinas de estado: el juego y cada luchador están siempre en un solo estado. Así evitamos casos raros como que un luchador golpee mientras está aturdido ([State](https://gameprogrammingpatterns.com/state.html)).
- Punto fijo Q8.8: guardamos las posiciones y velocidades multiplicadas por 256, para poder mover fracciones de píxel usando solo números enteros.
- Colisión AABB: el golpe y el cuerpo de cada luchador son rectángulos, y hay impacto cuando los dos se cruzan.

## 2. Fundamento

Los mandos solo miden y envían; todas las decisiones las toma la consola.

Al prender, la consola muestra un menú con PELEA y TRON. Con el joystick arriba o abajo se marca uno, y con el botón del joystick empieza, pero solo si los dos mandos están conectados (sus cuadritos en verde). Al terminar cualquiera de los dos juegos, mantener el botón 2 segundos vuelve al menú.

**Pelea.** Es entre un robot (J1) y un caballero (J2), sobre una isla con tres plataformas encima.

Cada jugador corre y salta con el joystick (tiene doble salto) y se baja de una plataforma empujándolo hacia abajo. Para golpear se mueve el mando: el giroscopio manda un 1 mientras hay movimiento. Mientras se mantiene el botón del joystick, el luchador se cubre con un escudo.

Cada golpe le sube el daño al rival, y entre más daño tiene, más lejos sale volando. Salirse de la isla no es perder de una vez, porque hay espacio para volver con el doble salto. Solo pierde una vida el que se va muy lejos de la pantalla. Cada uno tiene 3 vidas y gana el que deje al otro sin ninguna. Al final, con el botón se juega la revancha, y si se mantiene 2 segundos se vuelve al menú.

**Tron.** J1 sale a la izquierda en cian y J2 a la derecha en rojo, uno hacia el otro. Las motos avanzan solas y el joystick solo las hace girar; no se pueden devolver. Cada una deja una estela que no se borra. Pierde la ronda la que choque con la pared o con cualquier estela, incluida la suya. Si chocan las dos en el mismo cuadro, nadie suma. Con el botón, o sacudiendo el mando, se prende un turbo: va el doble de rápido 0,75 s, y hay 3 por ronda. Gana el primero que llegue a 3 rondas. Al final, botón = revancha y mantenerlo 2 s = volver al menú.

## 3. Etapa de diseño

### 3.1 Diagrama de caja negra

```mermaid
flowchart LR
    T[Mandos J1 y J2<br/>registros del G1] --> F[Firmware del juego<br/>femtoRV32]
    F --> P[Pantalla 64x64<br/>G4]
    F --> S[Sonido<br/>G5]
```

### 3.2 Características de la interfaz

Las direcciones salen de los README de cada grupo (26 de noviembre). Están todas en `firmware/hardware.h`, así que si alguna cambia solo se toca ese archivo.

**Mandos (G1, región `0x0047`).** La ESP32 de cada mando manda 30 tramas por segundo de 8 bytes a 115 200 baudios:

| Byte | 0 | 1 | 2 | 3 | 4 | 5 | 6 | 7 |
|---|---|---|---|---|---|---|---|---|
| Campo | Inicio | Jugador | Secuencia | Joystick X | Joystick Y | Botones | Ataque | Checksum |
| Valor | `0xAA` | 1 o 2 | 0 a 255 | −127 a 127 | −127 a 127 | bit 0: botón | bit 0: movimiento | XOR de los bytes 1 a 6 |

El periférico de mandos del G1 recibe esas tramas, revisa el checksum y guarda la última válida de cada jugador. Nosotros solo leemos sus registros una vez por cuadro:

| Dirección | Registro | Qué tiene |
|---|---|---|
| `0x0047_0000` | `JOY1_DATA` | J1: `[7:0]` X, `[15:8]` Y, `[16]` botón, `[17]` ataque, `[31:24]` secuencia |
| `0x0047_0004` | `JOY2_DATA` | J2, con los mismos campos |
| `0x0047_0008` | `STATUS` | bit 0 llegó algo de J1, bit 1 de J2, bit 2 error de UART, bit 3 error de checksum |

- En el menú, el joystick Y elige el juego y el botón empieza.
- En la pelea, el joystick X sirve para correr. En el Y, hacia arriba es saltar y hacia abajo es bajarse de una plataforma. El botón es el escudo.
- En el Tron, el joystick gira la moto (se toma el eje que más se empuja). El turbo se prende con el botón o sacudiendo el mando (el bit de golpe que pone la IMU). Solo cuenta el momento en que empieza, así que mantener el botón o un golpe de 150 ms gasta un solo turbo.
- El bit de ataque lo calcula el G3 con el giroscopio: vale 1 mientras el mando se mueve. Si se queda en 1, el luchador golpea cada 0,3 s.
- Un mando cuenta como conectado si su secuencia cambió en el último segundo.

**Pantalla (G4, región `0x0044`).**

| Dirección | Registro | Para qué lo usamos |
|---|---|---|
| `0x0044_0000` | `CONTROL` | Escribir 1 al iniciar para encenderla |
| `0x0044_0010` | `FRAME` | Esperar a que cambie antes de escribir el cuadro (máximo 1/60 s) |
| `0x0044_4000` a `0x0044_7FFC` | píxeles | El píxel (x, y) va en `0x0044_4000 + 4·(64·y + x)`, con el color `{R, G, B}` |

**Sonido (G5, región `0x0043`).** El periférico genera tonos con `FREQ` (`0x0043_0000`), `VOL` (`0x0043_0004`) y `CONTROL` (`0x0043_0008`, bit 0 = suena). Con el reloj de 27 MHz, `FREQ = f · 65536 / 46875`. Cada efecto del juego es un tono:

| Efecto | Tono | `FREQ` | Duración |
|---|---|---|---|
| Empezar | 880 Hz | 1230 | 0,1 s |
| Golpe | 220 Hz | 308 | 0,07 s |
| Caída (pierde una vida) | 110 Hz | 154 | 0,3 s |
| Fin | 523 Hz | 732 | 0,5 s |

Los dos juegos usan los mismos cuatro tonos. En el menú, el de 220 Hz es el clic al cambiar de opción y el de 880 Hz suena al elegir. En el Tron, 880 Hz suena al arrancar cada ronda, 220 Hz al prender un turbo, 110 Hz al chocar y 523 Hz al ganar.

Todos suenan con `VOL` = 64. Para apagar un efecto no ponemos `CONTROL` en 0 de golpe, porque la salida saltaría de ±VOL a 0 y se oiría un clic. Bajamos `VOL` a 32 y a 16, un cuadro cada uno, y después lo ponemos en 0 junto con `CONTROL` = 0. Así lo recomendó el G5, y le suma 2 cuadros (0,03 s) a cada efecto. Escribimos siempre palabras de 32 bits (`sw`).

**Botones de la consola (GPIO del SoC, `0x0041_0008`).** El botón 1 también sirve para empezar, pero es opcional: todo se puede hacer con el botón del joystick.

### 3.3 Diagrama de bloques

```mermaid
flowchart TB
    M[main.c<br/>bucle a 60 cuadros/s] --> U[menu.c<br/>menú y qué juego corre]
    U --> J[juego.c<br/>reglas de la pelea]
    U --> T[tron.c<br/>reglas y dibujo del Tron]
    U --> P[pantalla.c<br/>dibujo 64x64 y letras]
    T --> P
    J --> C[controles.c<br/>estado de los mandos]
    T --> C
    P --> H[hardware.c<br/>registros]
    C --> H
    M --> H
```

Separamos el código así para que solo `hardware.c` tenga direcciones de memoria. Si otro grupo cambia un registro, solo hay que tocar ese archivo.

### 3.4 Diagramas de flujo

Hicimos los diagramas con los símbolos de la norma ISO 5807.

Diagrama 1, la consola. No tiene terminal de fin porque el programa nunca termina: después de cada juego se vuelve al menú. Los dos juegos son procesos predefinidos y cada uno tiene su diagrama.

![Diagrama de flujo del menú](diagramas/flujo-menu.png)

Diagrama 2, la pelea. Empieza cuando se elige en el menú y termina volviendo al menú.

![Diagrama de flujo de la pelea](diagramas/flujo-juego-pelea.png)

Diagrama 3, lo que hace cada luchador en un cuadro. Es el proceso "Actualizar a J1 y a J2" del diagrama 2. El orden de las preguntas es la prioridad: si está aturdido o golpeando no hace nada más; si no, primero va el escudo, después el golpe y después el salto.

![Diagrama de flujo de actualizar un luchador](diagramas/flujo-actualizar-luchador.png)

Diagrama 4, el Tron. Leer el giro, el turbo y avanzar se hace para J1 y para J2. Primero se revisa si chocan las dos motos y después se mueven, así ninguna tiene ventaja por ir primero en el código.

![Diagrama de flujo del Tron](diagramas/flujo-tron.png)

### 3.5 Clasificación del flujo

| Unidad de control | Ruta de datos |
|---|---|
| Qué corre la consola (MENU, PELEA, TRON) y la opción marcada | Bytes de la trama recibida |
| Estado de la pelea (INICIO, JUGANDO, FIN) | Posición, velocidad, daño y vidas de cada luchador |
| Estado de cada luchador y sus contadores de tiempo | Coordenadas de la isla y las plataformas |
| Estado del Tron (CUENTA, CORRER, CHOQUE, FIN) y los contadores de avance y turbo | Posición y dirección de cada moto, rondas ganadas y el mapa de estelas de 64 × 64 |
| Las decisiones de los cuatro diagramas de flujo | Los 4 096 píxeles de la pantalla |

### 3.6 Máquinas de estado

Consola (`menu.c`):

```mermaid
stateDiagram-v2
    [*] --> MENU
    MENU --> PELEA: botón con PELEA marcada y J1, J2 conectados
    MENU --> TRON: botón con TRON marcado y J1, J2 conectados
    PELEA --> MENU: botón 2 s en el final
    TRON --> MENU: botón 2 s en el final
```

Pelea (`juego.c`). Desde el menú se entra directo a JUGANDO; cuando la pelea vuelve a INICIO, la consola regresa al menú:

```mermaid
stateDiagram-v2
    [*] --> JUGANDO
    JUGANDO --> FIN: un luchador sin vidas
    FIN --> JUGANDO: botón (revancha)
    FIN --> INICIO: botón 2 s (vuelve al menú)
```

Cada luchador:

```mermaid
stateDiagram-v2
    [*] --> QUIETO
    QUIETO --> CORRER: joystick X
    CORRER --> QUIETO: suelta
    QUIETO --> AIRE: joystick arriba
    CORRER --> AIRE: joystick arriba
    AIRE --> QUIETO: cae en la isla o una plataforma
    QUIETO --> GOLPE: mando en movimiento
    CORRER --> GOLPE: mando en movimiento
    AIRE --> GOLPE: mando en movimiento
    GOLPE --> QUIETO: 10 cuadros
    QUIETO --> ESCUDO: botón
    ESCUDO --> QUIETO: suelta el botón
    QUIETO --> ATURDIDO: recibe un golpe
    CORRER --> ATURDIDO: recibe un golpe
    AIRE --> ATURDIDO: recibe un golpe
    ATURDIDO --> AIRE: 14 cuadros
```

Valores que usamos (en punto fijo, 256 = 1 píxel):

| Regla | Valor |
|---|---|
| Isla | Y = 48, de X = 5 a 59 |
| Plataformas | Dos en Y = 36 y una en Y = 24; se atraviesan desde abajo |
| Correr | Aceleración 46, velocidad máxima 333 |
| Salto | −691, unos 24 píxeles de alto |
| Gravedad | +38 por cuadro, caída máxima 512 |
| Golpe | Dura 10 cuadros y pega del cuadro 3 al 7 |
| Al recibir un golpe | +7 % de daño y sale empujado con 150 + 4 × daño |
| Escudo | No sube el daño; solo empuja un poco (120) |
| Pierde una vida | Si se va más allá de X < −36, X > 90, Y > 120 o Y < −40 |
| Vidas | 3 por jugador; al reaparecer es invulnerable 100 cuadros |

Tron (`tron.c`):

```mermaid
stateDiagram-v2
    [*] --> CUENTA
    CUENTA --> CORRER: 90 cuadros (3, 2, 1)
    CORRER --> CHOQUE: alguna moto choca
    CHOQUE --> CUENTA: 90 cuadros, nadie tiene 3 rondas
    CHOQUE --> FIN: 90 cuadros, alguien tiene 3 rondas
    FIN --> CUENTA: botón (revancha, rondas en 0)
    FIN --> SALIR: botón 2 s (vuelve al menú)
```

Valores del Tron (aquí no hace falta punto fijo: las motos van de a un píxel):

| Regla | Valor |
|---|---|
| Arena | Filas 7 a 63 con pared amarilla; arriba va el marcador |
| Salida | J1 en (12, 35) hacia la derecha, J2 en (51, 35) hacia la izquierda |
| Velocidad | 1 píxel cada 2 cuadros (30 píxeles por segundo) |
| Turbo | 1 píxel cada cuadro durante 45 cuadros; 3 por ronda; se pide con el botón o con el golpe |
| Choque | El píxel de adelante no está libre en `mapa[]` (pared o estela) |
| Rondas para ganar | 3 |
| Pausas | 90 cuadros de cuenta antes de cada ronda y 90 mostrando quién ganó la ronda |

`mapa[]` es un arreglo de 64 × 64 bytes con el color de cada estela (0 = libre). La pantalla se arma copiando `mapa[]` de 4 en 4 bytes y pintando encima las cabezas y el marcador.

### 3.7 Conexión al SoC

El juego no ve los periféricos: ve direcciones. El `chip_select` del SoC mira los 16 bits altos de cada dirección y activa un solo bloque. Este es el diagrama de la consola completa, dibujado a mano:

![Conexión del firmware con el SoC: chip_select y regiones](diagramas/soc_chip_select.jpg)

| Región | Bloque | Grupo | Qué hace el juego |
|---|---|---|---|
| `0x0040` | UART del SoC | curso | — (el programa de pruebas usa el LED, bit 2 del control) |
| `0x0041` | GPIO | curso | Lee el botón de la consola |
| `0x0043` | Audio | G5 | Usa el driver `audio.h` del G5: `audio_tono()`, `audio_volumen()` y `audio_silencio()` |
| `0x0044` | Pantalla HUB75 | G4 | Espera `FRAME` y escribe los 4 096 píxeles |
| `0x0045` | Flash SPI | G2 | — (el juego no la usa) |
| `0x0047` | Mandos | G1 | Lee `JOY1_DATA`, `JOY2_DATA` y `STATUS` |
| el resto | RAM | curso | Programa, variables y el cuadro de 64 × 64 |

## 4. Implementación en C

| Archivo | Qué hace |
|---|---|
| `main.c` | El bucle: lee los mandos, corre un cuadro de la consola, manda el sonido, envía la imagen y espera 1/60 s |
| `menu.c` | El menú y `cuadro_consola()`, que decide si corre el menú, la pelea o el Tron y lo dibuja. La beta usa la misma función |
| `juego.c` | Las reglas de la pelea: estados, física, golpes, escudo, plataformas, vidas y revancha |
| `tron.c` | El Tron: motos, giros, turbo, estelas, choques, rondas y su dibujo |
| `controles.c` | Saca X, Y, botón y ataque del registro de cada mando y sabe si está conectado. Para la beta también arma la trama byte por byte |
| `pantalla.c` | Dibuja la pelea (isla, plataformas, robot, caballero, daño y vidas). También tiene `rect()` y `texto()` con letras de 3 × 5, que usan el menú y el Tron |
| `hardware.c` | Lee y escribe los registros de los periféricos: mandos, pantalla y botones. El sonido va por el driver del G5 (`Grupos/G5/audio/firmware/audio.h`), que `hardware.h` incluye |
| `crt0.S`, `linker.ld` | Los del ejemplo del curso; al `linker.ld` le alineamos la pila |

Para compilar, con el entorno del curso:

```
cd firmware
make        # firmware.hex
make web    # la beta
```

## 5. Pruebas

- El programa compila con `riscv64-unknown-elf-gcc -march=rv32i`. Con los dos juegos ocupa 11,6 KB de programa y 9,4 KB de variables (de 32 KB de RAM), y no usa multiplicación ni división (`objdump` no muestra `__mulsi3` ni `__divsi3`).
- Probamos los dos juegos en la beta: menú, pelea (escudo, golpes, caídas, ganador y revancha) y Tron (giros, turbo, choques, empate, rondas y ganador), y volver al menú.
- Comprobamos que los dos luchadores alcanzan las plataformas y que alguien que se sale de la isla puede volver con el doble salto.
- También corrimos el juego en una simulación del procesador del curso (`femtorv32_quark.v`, con Icarus Verilog), con modelos de los periféricos según el mapa de cada grupo: `sh correr.sh RUTA/femtorv32_quark.v juego` en [`pruebas/simulacion`](pruebas/simulacion). Recorre el menú, juega un Tron completo hasta GANA J1, vuelve al menú y empieza una pelea, y compara cada pantalla con lo esperado (RESULTADO: PASA o FALLA). En la simulación la cuenta del Tron dura 20 cuadros y la pausa entre rondas 30, en vez de 90, para que no tarde tanto. Cada cuadro cabe en los 450 000 ciclos que hay a 27 MHz.
- Para probar en la placa hicimos un programa aparte que prueba la pantalla, los mandos, los botones y el sonido sin PC: está en [`pruebas/`](pruebas/README.md).

La beta está en `web/pelea-beta.html` y se abre en el navegador. Usa el mismo código del juego y la página hace de los dos mandos:

- J1: `A` `D` correr, `W` saltar, `S` bajar, `G` mover el mando (golpe), `F` botón (escudo).
- J2: `←` `→` correr, `↑` saltar, `↓` bajar, `L` mover el mando, `K` botón.
- En el menú y en el Tron: `W` `S` (J1) o `↑` `↓` (J2) eligen; en el Tron `W` `A` `S` `D` y las flechas giran, y `F` y `K` (botón) o `G` y `L` (sacudir el mando) son el turbo.

## 6. Implementación en placa

La consola completa está en [`projecto/consola`](../../projecto/consola/README.md): el SoC con el GPIO, el sonido del G5 (`0x0043`), la pantalla del G4 (`0x0044`), la flash del G2 (`0x0045`) y los mandos del G1 (`0x0047`), sintetizada para la Tang Nano 9K. En la simulación de la consola completa corren nuestro programa de [`pruebas/`](pruebas/README.md) y el juego.

Falta probarla en la placa: primero el programa de pruebas y después el juego.

## 7. Uso de inteligencia artificial

Usamos Claude (Anthropic) como asistente durante todo el proyecto: para proponer y revisar el código en C, armar la beta web, generar los diagramas de flujo en draw.io, escribir y correr las simulaciones con Icarus Verilog, redactar partes de este README e integrar la consola completa en `projecto/consola`. Las decisiones del juego (personajes, controles, reglas, isla y plataformas) y la revisión de lo que se subió son nuestras. Cada integrante debe poder explicar su parte sin la herramienta.

## 8. Preguntas abiertas

- [x] G2: el `chip_select` ya decodifica `0x0047` (commit 31962ca), y la consola corre a 27 MHz en la Tang Nano 9K.
- [x] Mandos: el periférico es del G1, en `0x0047`, con el mismo formato que leemos (X, Y, botón en el bit 16, golpe en el bit 17 y secuencia).
- [x] G3: el golpe llega en la trama, en el bit 17 de `JOY1_DATA` y `JOY2_DATA`; no hay región `0x0046`.
- [ ] G5: ¿los tonos de los efectos suenan bien en el parlante? En especial 110 Hz. Se prueba en la placa.
- [ ] G4: ¿basta con esperar a que cambie `FRAME` para no ver la imagen partida, o hace falta un segundo framebuffer?
- [ ] G1 y G4: confirmar en la placa los pines nuevos de la consola: mandos en el 28 y panel en 48, 49 y 51 a 57.

## 9. Registro de avances y aportes

| Fecha | Integrante | Aporte | Estado |
|---|---|---|---|
| 2026-11-10 | Juan Esteban Salazar Cabra | README y diagrama de flujo | Hecho |
| 2026-11-10 | Juan Diego Vega Ramírez | Lógica del juego, recepción de la trama y bucle principal | Hecho |
| 2026-11-10 | Andrés Camilo Bermúdez Molina | Dibujo de la pantalla, registros de hardware y beta web | Hecho |
| 2026-11-11 | Juan Diego Vega Ramírez | Golpe con el giroscopio, escudo, pantalla de inicio y revancha | Hecho |
| 2026-11-11 | Andrés Camilo Bermúdez Molina | Dibujo del escudo y de las pantallas de inicio y fin | Hecho |
| 2026-11-11 | Juan Esteban Salazar Cabra | README y diagrama con el escudo y la revancha | Hecho |
| 2026-11-19 | Juan Diego Vega Ramírez | Isla más grande, plataformas, caída más lenta y empuje según el daño | Hecho |
| 2026-11-19 | Andrés Camilo Bermúdez Molina | Dibujos del robot y el caballero, plataformas y beta final | Hecho |
| 2026-11-19 | Juan Esteban Salazar Cabra | README final y los dos diagramas de flujo | Hecho |
| 2026-11-26 | Juan Diego Vega Ramírez | Lectura de los mandos por los registros (`controles.c`) y bucle sin sondeo de la UART | Hecho |
| 2026-11-26 | Andrés Camilo Bermúdez Molina | `hardware.c` con el mapa de los otros grupos: pantalla en `0x0044`, sonido por tonos en `0x0043`, mandos en `0x0047`, botones del GPIO y reloj de 27 MHz; beta actualizada | Hecho |
| 2026-11-26 | Juan Esteban Salazar Cabra | README con la interfaz real, programa de pruebas en la FPGA y su simulación con los periféricos nuevos | Hecho |
| 2026-11-26 | Juan Esteban Salazar Cabra | Quitó del README las preguntas abiertas y este registro; se restituyen el 3 de diciembre (secciones 8 y 9) | Corregido |
| 2026-11-29 | Andrés Camilo Bermúdez Molina | Bajada de `VOL` por pasos al apagar un efecto, pedida por el G5 (#24) | Hecho |
| 2026-12-02 | Juan Esteban Salazar Cabra | Integración de la consola completa en `projecto/consola` (audio G5, pantalla G4, flash G2 y mandos G1), con Claude: SoC, pines, `Makefile`, diagnóstico y simulación | Hecho |
| 2026-12-03 | Juan Diego Vega Ramírez | Comprobaciones PASA/FALLA en la simulación del programa de pruebas, con Claude | Hecho |
| 2026-12-03 | Andrés Camilo Bermúdez Molina | Diagrama a mano de la conexión al SoC (sección 3.7) | Hecho |
| 2026-12-03 | Los tres | Prueba de la consola en la placa: diagnóstico, programa de pruebas y juego | Pendiente |
| 2026-12-06 | Juan Diego Vega Ramírez | Segundo juego: Tron (`tron.c`, `tron.h`) y `empezar_pelea()` pública para entrar desde el menú, con Claude | Hecho |
| 2026-12-06 | Andrés Camilo Bermúdez Molina | Menú para elegir el juego (`menu.c`, `menu.h`), `main.c`, letras D, I, M, O y T, colores en `pantalla.h`, `Makefile` y beta con los dos juegos, con Claude | Hecho |
| 2026-12-06 | Juan Esteban Salazar Cabra | README con el Tron y el menú, diagramas de flujo 1, 2 y 4, y simulación del menú, el Tron y la pelea, con Claude | Hecho |
| 2026-12-10 | Juan Diego Vega Ramírez | En el Tron, sacudir el mando (golpe de la IMU) también prende el turbo, con Claude | Hecho |
| 2026-12-10 | Juan Esteban Salazar Cabra | README, diagrama 4 y simulación con el turbo por sacudida, con Claude | Hecho |
| 2026-12-12 | Andrés Camilo Bermúdez Molina | El juego y las pruebas usan el driver de audio del G5 (`audio.h`) en vez de escribir los registros a mano, como pidió el informe. Simulación sin cambios en el sonido, con Claude | Hecho |
