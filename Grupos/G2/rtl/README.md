# Grupos/G2/rtl — RTL, bancos de prueba y flujo de herramientas

Subgrupo G2 (Memorias, Flash SPI `W25Q64JV`). Descripción de la arquitectura y diagramas: [`../README.md`](../README.md) (secciones 3.1 a 3.6).

## Archivos

| Archivo | Función |
| :--- | :--- |
| `spi_flash_controller.v` | Núcleo SPI Modo 0 (FSMD): `spi_tick_gen`, `spi_fsm_control` (tabla ASMD T0–T12) y `spi_datapath` (`len` dinámico, 2-FF en `spi_miso`, `done` retenido). |
| `peripheral_spi_flash.v` | Adaptador MMIO en `0x0045_0000` – `0x0045_000C`: decodificador one-hot, registros, `start` de un ciclo y `d_out` registrada. |
| `g2_flash.cst` | Restricciones físicas de la Tang Nano 9K (coinciden con las de `projecto/consola`). |
| `Makefile` | Objetivos `sim`, `lint`, `synth`, `pnr`, `wave`, `clean`. |
| `tb/tb_spi_flash_controller.v` | Banco autoverificado del núcleo SPI (12 casos). |
| `tb/tb_peripheral_spi_flash.v` | Banco autoverificado del adaptador MMIO con el núcleo real y un modelo de Flash (8 casos). |
| `tb/asmd_cov_monitor.v` | Monitor que identifica en cada ciclo la fila T0–T12 ejecutada y la acumula por caso. |

> `spi_flash_controller.v` y `peripheral_spi_flash.v` también los compila la consola (`projecto/consola/Makefile`). Cambiar sus nombres de módulo o de puertos rompe la consola.

## Uso

```bash
cd Grupos/G2/rtl
make sim        # corre los dos bancos; termina con error si alguno da FALLA
make sim-ctrl   # solo tb_spi_flash_controller
make sim-peri   # solo tb_peripheral_spi_flash
make lint       # iverilog -Wall + Yosys (jerarquía y ausencia de latches)
make synth      # síntesis Yosys para Gowin
make wave       # simula y abre el .vcd en GTKWave (WAVE_TB=tb_spi_flash_controller para el núcleo)
make clean
```

Resultado de referencia de `make sim` (Icarus Verilog 12, `-Wall` sin avisos): `tb_spi_flash_controller` $67$ `PASA` / $0$ `FALLA` y `tb_peripheral_spi_flash` $54$ `PASA` / $0$ `FALLA`.

## Trazabilidad con la tabla ASMD (filas T0–T12)

Cada caso declara las filas que debe ejercitar; el monitor `tb/asmd_cov_monitor.v` las detecta en el RTL y el banco imprime `PASA` o `FALLA` por caso. Al final se imprime la tabla con las veces que se ejercitó cada fila y se comprueba que las $13$ aparecen. Los mensajes de cada comprobación llevan su fila, por ejemplo `[T12] done = 1, busy = 0 al terminar`.

Filas: T0 `rst` · T1 `IDLE` sin `start` · T2 `IDLE` con `start` · T3/T4 `LOAD_CMD` sin/con `sclk_tick` · T5/T6 `SCLK_LOW` sin/con `sclk_tick` · T7 `SCLK_HIGH` sin `sclk_tick` · T8 bit intermedio · T9 fin de byte (quedan bytes) · T10 fin de trama · T11/T12 `STOP` sin/con `sclk_tick`.

### `tb_spi_flash_controller.v`

| Caso | Qué prueba | Filas objetivo |
| :---: | :--- | :--- |
| 1 | Reset síncrono y reposo `IDLE` | T0, T1 |
| 2 | `len = 1` (WREN `0x06`) | T2, T4 – T8, T10 – T12 |
| 3 | `len = 2` (RDSR `0x05`) | T2, T4 – T12 |
| 4 | `len = 4` (Sector Erase `0x20`) | T2, T4 – T12 |
| 5 | `len = 5` (Read `0x03`, relleno `0x00`) | T2, T4 – T12 |
| 6 | `len = 5` (Page Program `0x02`) | T2, T4 – T12 |
| 7 | `done` retenido sin `start` | T1 |
| 8 | `start` limpia `done` y levanta `busy` | T2, T12 |
| 9 | `start` espurio durante una trama se ignora | T7 – T10 |
| 10 | `cs_hold` y lectura en ráfaga | T1, T2, T12 |
| 11 | Sincronizador 2-FF en `spi_miso` | — (camino de datos) |
| 12 | Reset a mitad de trama | T0 (desde un estado distinto de `IDLE`), T2 |

### `tb_peripheral_spi_flash.v`

| Caso | Qué prueba | Filas objetivo |
| :---: | :--- | :--- |
| 1 | Decodificador local one-hot | — (combinacional) |
| 2 | Reset y lectura/escritura de registros | T1 |
| 3 | Pulso `start` de un ciclo con `busy = 0` | T1, T2, T4 – T8, T10 – T12 |
| 4 | `start` ignorado y registros protegidos con `busy = 1` | T7 – T10 |
| 5 | `d_out` registrada durante lecturas (`cs && rd`) | T1 |
| 6 | Lectura inmediata tras `start` (sin `done` viejo) | T1, T2, T12 |
| 7 | Lectura de Flash extremo a extremo y ráfaga con `cs_hold` | T2, T9, T10, T12 |
| 8 | Reset del adaptador y del núcleo | T0 |

## Historial de cambios del directorio

`bram_prog_data.v`, `g2_mem_top.v` y `tb/tb_spi_flash.v` ya no existen: el banco único se sustituyó por los dos bancos de arriba, y el `Makefile` se actualizó en consecuencia.
