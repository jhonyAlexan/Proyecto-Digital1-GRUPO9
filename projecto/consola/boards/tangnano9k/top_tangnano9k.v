// =============================================================================
// top_tangnano9k.v — Adapta el SoC completo de la consola a la Sipeed Tang Nano 9K
//
//   Reloj:    27 MHz (pin 52)
//   Reset:    botón S1 (pin 4), activo en bajo
//   Botón:    S2 (pin 3), activo en bajo            -> BOTONES[0]
//   LEDs:     6 LEDs de la tarjeta, ACTIVOS EN BAJO (0 = encendido)
//               led[4:0] = LEDs del GPIO [4:0]   led[5] = LED de la UART (bit 2 del control)
//   UART PC:  TX pin 17, RX pin 18, por el mismo cable USB (chip BL702)
//   Mandos:   pin 28  <- TX de la ESP32 de la consola (G1)
//   Audio:    pines 25, 26, 27 -> BCLK, LRC, DIN del MAX98357A (G5)
//   Pantalla: HUB75 en 76, 77, 48, 49, 51, 53-57, 29, 30, 33, 34 (G4; ver el .cst)
//   Flash:    pines 59-62, memoria SPI de la tarjeta (G2)
//
// La tarjeta trabaja al revés que el SoC (0 = presionado / 0 = encendido),
// así que aquí se invierten las señales: dentro del SoC siempre 1 = activo.
// =============================================================================
module top_tangnano9k (
    input        clk,          // 27 MHz
    input        btn_s1,       // reset (presionado = 0)
    input        btn_s2,       // pulsador de usuario (presionado = 0)
    output [5:0] led,          // LEDs de la tarjeta (0 = encendido)
    input        uart_rx,
    output       uart_tx,

    input        uart_mandos,  // TX de la ESP32 de la consola

    output       audio_bclk,
    output       audio_lrclk,
    output       audio_din,

    output       r1, g1, b1,
    output       r2, g2, b2,
    output       addr_a, addr_b, addr_c, addr_d, addr_e,
    output       hub75_clk,
    output       hub75_lat,
    output       hub75_oe,

    output       spi_cs_n,
    output       spi_sclk,
    output       spi_mosi,
    input        spi_miso
);

  wire [7:0] leds_soc;
  wire       led_uart;

  SOC #(
      .CLK_FREQ   (27_000_000),  // ¡Si se deja en 25 MHz, las UART reciben y envían basura!
      .BAUD       (115200),
      .BAUD_MANDOS(115200),
      .CICLOS_BCLK(18)           // audio: 27 MHz / 18 = 1,5 MHz de BCLK
  ) soc (
      .clk        (clk),
      .resetn     (btn_s1),
      .LEDS       (led_uart),
      .RXD        (uart_rx),
      .TXD        (uart_tx),
      .BOTONES    ({3'b000, ~btn_s2}),
      .LEDS_EXT   (leds_soc),
      .RX_MANDOS  (uart_mandos),
      .AUDIO_BCLK (audio_bclk),
      .AUDIO_LRCLK(audio_lrclk),
      .AUDIO_DIN  (audio_din),
      .r1         (r1),
      .g1         (g1),
      .b1         (b1),
      .r2         (r2),
      .g2         (g2),
      .b2         (b2),
      .addr_a     (addr_a),
      .addr_b     (addr_b),
      .addr_c     (addr_c),
      .addr_d     (addr_d),
      .addr_e     (addr_e),
      .hub75_clk  (hub75_clk),
      .hub75_lat  (hub75_lat),
      .hub75_oe   (hub75_oe),
      .spi_cs_n   (spi_cs_n),
      .spi_sclk   (spi_sclk),
      .spi_mosi   (spi_mosi),
      .spi_miso   (spi_miso)
  );

  assign led = ~{led_uart, leds_soc[4:0]};

endmodule
