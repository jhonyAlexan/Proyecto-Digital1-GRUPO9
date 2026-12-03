// =============================================================================
// SOC.v — Sistema en chip (SoC) de la consola, con el procesador FemtoRV32 Quark
//
// Basado en el SoC del repositorio del curso:
//   johnnycubides/digital-electronic-1-101/fpga-example/colorlight-5a-75e/femtoriscv
//
// Integración completa: todos los periféricos de los grupos conectados al bus.
// Cada periférico se toma de la carpeta de su grupo (ver el Makefile).
//
// Bloques:
//   CPU          FemtoRV32 Quark: ejecuta el programa (instrucciones RV32I)
//   chip_select  Decodificador de direcciones: decide qué bloque atiende cada acceso
//   RAM          Memoria de programa y datos (32 KB), cargada con firmware.hex
//   UART         Comunicación serial con el PC
//   GPIO         Botones y LEDs de la tarjeta
//   MULT         Multiplicador por hardware
//   AUDIO        Tonos por I2S al MAX98357A (G5)            Grupos/G5/audio/rtl
//   PANTALLA     Panel HUB75 de 64 x 64 (G4)                 Grupos/G4/rtl
//   FLASH        Memoria Flash SPI de la tarjeta (G2)        Grupos/G2/rtl
//   MANDOS       Mandos de los dos jugadores por UART (G1)   Grupos/G1/mandos/rtl
//
// MAPA DE MEMORIA (los 16 bits altos de la dirección eligen el bloque):
//   0x0040_xxxx  chip0  UART      DATO +0x08, CONTROL +0x10 (bit 2 = LED)
//   0x0041_xxxx  chip1  GPIO      LEDS +0x04, BOTONES +0x08
//   0x0042_xxxx  chip2  MULT      A +0x04, B +0x08, INIT +0x0C, RESULT +0x10, DONE +0x14
//   0x0043_xxxx  chip3  AUDIO     FREQ +0x0, VOL +0x4, CONTROL +0x8
//   0x0044_xxxx  chip4  PANTALLA  CONTROL +0x00, BRIGHT +0x04, STATUS +0x08, FRAME +0x10,
//                                 píxeles desde +0x4000 (4·(64·y + x))
//   0x0045_xxxx  chip5  FLASH     CTRL_STAT +0x0, CMD_ADDR +0x4, TX_DATA +0x8, RX_DATA +0xC
//   0x0047_xxxx  chip7  MANDOS    JOY1_DATA +0x0, JOY2_DATA +0x4, STATUS +0x8
//   cualquier otra      RAM (en la práctica, 0x0000_0000 a 0x0000_7FFF)
//
// Todos los periféricos usan el mismo bus: cs, rd (mem_rstrb), wr (|mem_wmask) o
// wmask, addr, d_in; y entregan d_out registrado en el flanco de cs & rd, que el
// procesador lee en el ciclo siguiente a través de chip_select.
// =============================================================================
module SOC #(
    parameter CLK_FREQ    = 25_000_000,  // Frecuencia del reloj en Hz (la fija cada tarjeta)
    parameter BAUD        = 115200,      // UART del PC
    parameter BAUD_MANDOS = 115200,      // UART de los mandos (ESP32 de la consola)
    parameter CICLOS_BCLK = 16           // Audio: ciclos por bit de I2S (16 a 25 MHz, 18 a 27 MHz)
) (
    input        clk,         // Reloj del sistema
    input        resetn,      // Reset activo en bajo (0 = reiniciar)
    output [0:0] LEDS,        // LED controlado por el bit 2 del control de la UART
    input        RXD,         // UART del PC: recepción
    output       TXD,         // UART del PC: transmisión
    input  [3:0] BOTONES,     // Pulsadores externos (1 = presionado)
    output [7:0] LEDS_EXT,    // LEDs externos (1 = encendido)

    // Mandos (G1): TX de la ESP32 de la consola
    input        RX_MANDOS,

    // Audio (G5): I2S hacia el MAX98357A
    output       AUDIO_BCLK,
    output       AUDIO_LRCLK,
    output       AUDIO_DIN,

    // Pantalla (G4): panel HUB75 de 64 x 64
    output       r1, g1, b1,
    output       r2, g2, b2,
    output       addr_a, addr_b, addr_c, addr_d, addr_e,
    output       hub75_clk,
    output       hub75_lat,
    output       hub75_oe,

    // Flash (G2): memoria SPI
    output       spi_cs_n,
    output       spi_sclk,
    output       spi_mosi,
    input        spi_miso
);

  // ===========================================================================
  // 1. PROCESADOR
  // El bus de memoria tiene 5 señales principales:
  //   mem_addr   dirección que el procesador quiere leer o escribir
  //   mem_wdata  dato que el procesador quiere escribir
  //   mem_wmask  qué bytes se escriben (0000 = no es una escritura)
  //   mem_rstrb  pulso que indica una lectura
  //   mem_rdata  dato que llega al procesador cuando lee
  // ===========================================================================
  wire [31:0] mem_addr;
  wire [31:0] mem_rdata;
  wire        mem_rstrb;
  wire [31:0] mem_wdata;
  wire [ 3:0] mem_wmask;

  FemtoRV32 CPU (
      .clk      (clk),
      .reset    (resetn),
      .mem_addr (mem_addr),
      .mem_rdata(mem_rdata),
      .mem_rstrb(mem_rstrb),
      .mem_wdata(mem_wdata),
      .mem_wmask(mem_wmask),
      .mem_rbusy(1'b0),
      .mem_wbusy(1'b0)
  );

  // Señales de lectura y escritura comunes a todos los periféricos
  wire wr = |mem_wmask;  // 1 si el procesador está escribiendo
  wire rd = mem_rstrb;   // 1 si el procesador está leyendo

  // ===========================================================================
  // 2. DECODIFICADOR DE DIRECCIONES (chip select)
  // Activa UNA señal cs según la dirección, y devuelve al procesador el dato
  // del bloque seleccionado.
  // ===========================================================================
  wire [7:0] cs;
  wire cs_uart     = cs[0];  // 0x0040_xxxx
  wire cs_gpio     = cs[1];  // 0x0041_xxxx
  wire cs_mult     = cs[2];  // 0x0042_xxxx
  wire cs_audio    = cs[3];  // 0x0043_xxxx
  wire cs_pantalla = cs[4];  // 0x0044_xxxx
  wire cs_flash    = cs[5];  // 0x0045_xxxx
  wire cs_ram      = cs[6];  // cualquier otra dirección
  wire cs_mandos   = cs[7];  // 0x0047_xxxx

  wire [31:0] uart_dout;
  wire [31:0] gpio_dout;
  wire [31:0] mult_dout;
  wire [31:0] audio_dout;
  wire [31:0] pantalla_dout;
  wire [31:0] flash_dout;
  wire [31:0] RAM_rdata;
  wire [31:0] mandos_dout;

  chip_select chip_select (
      .mem_addr  (mem_addr),
      .chip0_dout(uart_dout),      // 0x0040_xxxx
      .chip1_dout(gpio_dout),      // 0x0041_xxxx
      .chip2_dout(mult_dout),      // 0x0042_xxxx
      .chip3_dout(audio_dout),     // 0x0043_xxxx
      .chip4_dout(pantalla_dout),  // 0x0044_xxxx
      .chip5_dout(flash_dout),     // 0x0045_xxxx
      .chip6_dout(RAM_rdata),      // RAM
      .chip7_dout(mandos_dout),    // 0x0047_xxxx
      .cs        (cs),
      .mem_rdata (mem_rdata)
  );

  // ===========================================================================
  // 3. MEMORIA RAM (programa + datos + pila)
  // ===========================================================================
  Memory RAM (
      .clk      (clk),
      .mem_addr (mem_addr),
      .mem_rdata(RAM_rdata),
      .mem_rstrb(cs_ram & rd),
      .mem_wdata(mem_wdata),
      .mem_wmask({4{cs_ram}} & mem_wmask)
  );

  // ===========================================================================
  // 4. UART  (base 0x0040_0000)
  //   +0x08  DATO     escribir: byte a transmitir   | leer: byte recibido
  //   +0x10  CONTROL  escribir: bit0 = transmitir, bit1 = confirmar recepción,
  //                             bit2 = LED de la tarjeta
  //                   leer:     bit9 = transmisor ocupado, bit8 = dato recibido,
  //                             bit7 = error de recepción
  // ===========================================================================
  peripheral_uart #(
      .clk_freq(CLK_FREQ),
      .baud    (BAUD)
  ) per_uart (
      .clk    (clk),
      .rst    (!resetn),
      .d_in   (mem_wdata),
      .cs     (cs_uart),
      .addr   (mem_addr),
      .rd     (rd),
      .wr     (wr),
      .d_out  (uart_dout),
      .uart_tx(TXD),
      .uart_rx(RXD),
      .ledout (LEDS[0])
  );

  // ===========================================================================
  // 5. GPIO  (base 0x0041_0000)
  //   +0x04  LEDS     L/E  bits [7:0]: LEDs externos (1 = encendido)
  //   +0x08  BOTONES  L    bits [3:0]: pulsadores (1 = presionado)
  // ===========================================================================
  perip_gpio gpio (
      .clk    (clk),
      .reset  (!resetn),
      .d_in   (mem_wdata),
      .cs     (cs_gpio),
      .addr   (mem_addr),
      .rd     (rd),
      .wr     (wr),
      .d_out  (gpio_dout),
      .botones(BOTONES),
      .leds   (LEDS_EXT)
  );

  // ===========================================================================
  // 6. MULTIPLICADOR  (base 0x0042_0000)
  //   ¡Cuidado! El resultado solo se conserva unos 30 ciclos después de DONE.
  // ===========================================================================
  peripheral_mult mult1 (
      .clk  (clk),
      .reset(!resetn),
      .d_in (mem_wdata),
      .cs   (cs_mult),
      .addr (mem_addr),
      .rd   (rd),
      .wr   (wr),
      .d_out(mult_dout)
  );

  // ===========================================================================
  // 7. AUDIO  (base 0x0043_0000)  — G5
  //   +0x0  FREQ     [15:0]  tono: FREQ = f · 65 536 / fs   (fs = 46 875 Hz a 27 MHz)
  //   +0x4  VOL      [6:0]   volumen de 0 a 127
  //   +0x8  CONTROL  [0]     1 = suena, 0 = silencio
  //   El periférico elige el registro con addr[3:2]; se escriben palabras de 32 bits.
  // ===========================================================================
  peripheral_audio #(
      .CICLOS_BCLK(CICLOS_BCLK)
  ) audio (
      .clk        (clk),
      .rst        (!resetn),
      .cs         (cs_audio),
      .rd         (rd),
      .wr         (wr),
      .addr       (mem_addr[3:0]),
      .d_in       (mem_wdata),
      .d_out      (audio_dout),
      .ack        (),
      .audio_bclk (AUDIO_BCLK),
      .audio_lrclk(AUDIO_LRCLK),
      .audio_din  (AUDIO_DIN)
  );

  // ===========================================================================
  // 8. PANTALLA HUB75 64 x 64  (base 0x0044_0000)  — G4
  //   +0x00 CONTROL [0] EN   +0x04 BRIGHT   +0x08 STATUS   +0x10 FRAME (cuenta barridos)
  //   +0x4000 a +0x7FFC  píxeles: 4·(64·y + x), color {R,G,B} en [2:0]
  // ===========================================================================
  wire [2:0] hub75_rgb0, hub75_rgb1;
  wire [4:0] hub75_row;

  peripheral_hub75 #(
      .CLK_DIV      (2),
      .DISPLAY_TICKS(1024)
  ) pantalla (
      .clk       (clk),
      .rst       (!resetn),
      .cs        (cs_pantalla),
      .rd        (rd),
      .addr      (mem_addr),
      .d_in      (mem_wdata),
      .wmask     (mem_wmask),
      .d_out     (pantalla_dout),
      .hub75_rgb0(hub75_rgb0),
      .hub75_rgb1(hub75_rgb1),
      .hub75_row (hub75_row),
      .hub75_clk (hub75_clk),
      .hub75_lat (hub75_lat),
      .hub75_oe  (hub75_oe)
  );

  assign {r1, g1, b1} = hub75_rgb0;
  assign {r2, g2, b2} = hub75_rgb1;
  assign {addr_e, addr_d, addr_c, addr_b, addr_a} = hub75_row;

  // ===========================================================================
  // 9. FLASH SPI  (base 0x0045_0000)  — G2
  //   +0x0 CTRL_STAT  [0] start  [1] cs_hold  [8] busy  [9] done
  //   +0x4 CMD_ADDR   [31:24] comando  [23:0] dirección
  //   +0x8 TX_DATA    [7:0]
  //   +0xC RX_DATA    [7:0]
  // ===========================================================================
  peripheral_spi_flash flash (
      .clk     (clk),
      .rst     (!resetn),
      .cs      (cs_flash),
      .rd      (rd),
      .addr    (mem_addr),
      .d_in    (mem_wdata),
      .wmask   (mem_wmask),
      .d_out   (flash_dout),
      .spi_cs_n(spi_cs_n),
      .spi_sclk(spi_sclk),
      .spi_mosi(spi_mosi),
      .spi_miso(spi_miso)
  );

  // ===========================================================================
  // 10. MANDOS  (base 0x0047_0000)  — G1
  //   +0x0  JOY1_DATA  [7:0] X  [15:8] Y  [16] botón  [17] golpe  [31:24] secuencia
  //   +0x4  JOY2_DATA  igual para el jugador 2
  //   +0x8  STATUS     [0] P1_VALID  [1] P2_VALID  [2] UART_ERROR  [3] CHECKSUM_ERROR
  //   Solo lectura. X e Y son con signo (int8_t en C).
  // ===========================================================================
  peripheral_mandos #(
      .CLK_HZ(CLK_FREQ),
      .BAUD  (BAUD_MANDOS)
  ) mandos (
      .clk      (clk),
      .reset    (!resetn),
      .d_in     (mem_wdata),
      .cs       (cs_mandos),
      .addr     (mem_addr),
      .rd       (rd),
      .wr       (wr),
      .d_out    (mandos_dout),
      .uart_rx  (RX_MANDOS),
      .joy1_data(),
      .joy2_data(),
      .status   ()
  );

endmodule
