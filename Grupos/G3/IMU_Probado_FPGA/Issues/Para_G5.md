Para la tarea solicitada por el G5:

### 1. Módulo para instanciar (`imu_mando.v`)
* **Archivos necesarios:** `imu_mando.v`, `spi_master.v` y `detector_golpe.v` (ya no se usa el uart)
* **Parámetro:** `CLK_FREQ` (por defecto `27_000_000`, ajusta automáticamente todos los tiempos internos).
* **Puertos y polaridad:**
  * `clk` (entrada): Reloj del sistema (27 MHz).
  * `rst_n` (entrada): **Activo en bajo** (`0` reinicia la FSM y los registros, `1` operación normal).
  * `sclk`, `mosi`, `cs_n` (salidas) y `miso` (entrada): Bus SPI Modo 0 hacia el BMI160.
  * `golpe` (salida de 1 bit): Señal interna de 1 bit (`1` durante 150 ms al detectar golpe, `0` en reposo) lista para conectar directo al bit `punch` del empaquetador de G1.
* **Testbench:** Se agregò`tb_imu_mando.v` 

### 2. Ideas para la PCB
* **Alimentación:** **3.3V** estrictos (`VCC` a `3V3`, `GND` a `GND`). *No conectar a 5V.*
* **Orden de pines del módulo (de izquierda a derecha mirando los pines arriba):**
  `VIN (3.3V)` | `3V3` | `GND` | `SCL (sclk)` | `SDA (mosi)` | `SAO (miso)` | `CS (cs_n)` | `INT1` | `INT2`
* **Conexiones adicionales:** No requiere resistencias pull-up externas ni conectar `INT1`/`INT2`. Solo se conectan los 4 hilos SPI (`SCL`, `SDA`, `SAO`, `CS`) + `3V3` y `GND`.

### 3. Conflicto mencionado
* Nuestro SPI usa: `Pin 25` (`sclk`), `Pin 26` (`mosi`), `Pin 27` (`miso`) y **`Pin 28` (`cs_n`)**.
* Como mencionan que su UART usa los pines **28 y 29**, se puede mover el UART **pines 29 y 30** (o avisarnos si prefieren que movamos `cs_n`) para que no se crucen los pines
