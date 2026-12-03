// =============================================================================
// tb_consola.v — Banco de prueba de la consola completa
//
// El SoC real (SOC.v con todos los periféricos de los grupos) rodeado de modelos
// de lo que hay afuera de la FPGA:
//   - Panel HUB75 virtual (el del banco del G4): reconstruye la imagen desde los
//     pines r1..b2, addr_a..e, CLK, LAT y OE, y la guarda en build/<nombre>.txt
//   - ESP32 de la consola: envía por RX_MANDOS las tramas de 8 bytes del G1/G5
//     (0xAA, jugador, secuencia, X, Y, botón, golpe, XOR) de J1 y J2, 30 por segundo
//   - MAX98357A: decodifica el I2S y mide la frecuencia y la amplitud del tono
//   - Flash SPI (modelo del banco del G2): responde el comando 0x03
//   - PC: imprime lo que el programa envía por TXD
//
// Uso (desde projecto/consola):
//   make sim-consola HEX=../../Grupos/G6/pruebas/pruebas.hex ARGS=+escenario=pruebas
//   make sim-consola HEX=../../Grupos/G6/firmware/firmware.hex ARGS=+escenario=juego
//   make sim-consola PROG=consola ARGS=+escenario=consola
// Para ver las imágenes:  python3 sim/panel_png.py build/*.txt
// =============================================================================
`timescale 1ns/1ps
module tb_consola;
  localparam integer CLK_FREQ = 27_000_000;
  localparam integer BAUD     = 115200;
  localparam real    BIT_NS   = 1.0e9 / BAUD;      // 8680 ns por bit
  localparam real    CUADRO_NS = 1.0e9 / 60;       // 16,7 ms

  reg clk = 0;
  always #18.5 clk = ~clk;                          // 27 MHz
  reg       resetn = 0;
  reg [3:0] botones = 0;
  reg       rx_mandos = 1;
  reg       spi_miso = 0;

  wire       led;
  wire [7:0] leds_ext;
  wire       txd;
  wire       bclk, lrclk, din;
  wire       r1, g1, b1, r2, g2, b2, a, b, c, d, e, hclk, lat, oe;
  wire       spi_cs_n, spi_sclk, spi_mosi;

  SOC #(
      .CLK_FREQ   (CLK_FREQ),
      .BAUD       (BAUD),
      .BAUD_MANDOS(BAUD),
      .CICLOS_BCLK(18)
  ) uut (
      .clk(clk), .resetn(resetn), .LEDS(led), .RXD(1'b1), .TXD(txd),
      .BOTONES(botones), .LEDS_EXT(leds_ext), .RX_MANDOS(rx_mandos),
      .AUDIO_BCLK(bclk), .AUDIO_LRCLK(lrclk), .AUDIO_DIN(din),
      .r1(r1), .g1(g1), .b1(b1), .r2(r2), .g2(g2), .b2(b2),
      .addr_a(a), .addr_b(b), .addr_c(c), .addr_d(d), .addr_e(e),
      .hub75_clk(hclk), .hub75_lat(lat), .hub75_oe(oe),
      .spi_cs_n(spi_cs_n), .spi_sclk(spi_sclk), .spi_mosi(spi_mosi), .spi_miso(spi_miso)
  );

  integer k;
  integer ciclo = 0;
  always @(posedge clk) ciclo <= ciclo + 1;

  // ===========================================================================
  // PC: lo que el programa envía por la UART
  // ===========================================================================
  reg [7:0] car;
  always @(negedge txd) if (resetn) begin
    #(BIT_NS * 1.5);
    for (k = 0; k < 8; k = k + 1) begin
      car[k] = txd;
      #(BIT_NS);
    end
    if (car != 8'h0D) $write("%c", car);
  end

  // ===========================================================================
  // Panel HUB75 virtual (copiado de Grupos/G4/rtl/tb/tb_peripheral_hub75.v)
  // ===========================================================================
  wire [2:0] rgb0 = {r1, g1, b1}, rgb1 = {r2, g2, b2};
  wire [4:0] fila = {e, d, c, b, a};
  reg  [5:0] sr[0:63];
  reg  [2:0] img[0:4095];
  integer pulsos = 0, pulsos_lat = 0, filas = 0, p;
  always @(posedge hclk) if (resetn) begin
    for (p = 63; p > 0; p = p - 1) sr[p] = sr[p-1];
    sr[0] = {rgb0, rgb1};
    pulsos = pulsos + 1;
    if (lat) pulsos_lat = pulsos_lat + 1;
  end
  always @(posedge lat) if (resetn) pulsos_lat = 0;
  always @(negedge lat) if (resetn) begin
    if (pulsos_lat == 0 && pulsos == 64) begin
      for (p = 0; p < 64; p = p + 1) begin
        img[{1'b0, fila, 6'b0} + p] = sr[63-p][5:3];
        img[{1'b1, fila, 6'b0} + p] = sr[63-p][2:0];
      end
      filas = filas + 1;
    end
    pulsos = 0;
  end

  task guardar_panel(input [8*32-1:0] nombre);
    integer f, i;
    reg [8*40-1:0] ruta;
    begin
      $sformat(ruta, "build/%0s.txt", nombre);
      f = $fopen(ruta, "w");
      for (i = 0; i < 4096; i = i + 1) $fwrite(f, "%0d", img[i]);
      $fclose(f);
      $display("[%0d ms] panel guardado en %0s (filas mostradas %0d, FRAME %0d, LEDs %b, LED UART %b)",
               $time / 1000000, ruta, filas, uut.pantalla.frame_count, leds_ext[4:0], led);
    end
  endtask

  // ===========================================================================
  // ESP32 de la consola: tramas de los mandos por RX_MANDOS
  // ===========================================================================
  reg       mandos_on = 0;
  reg [7:0] j1x = 0, j1y = 0, j1b = 0, j1a = 0, j2x = 0, j2y = 0, j2b = 0, j2a = 0;
  reg [7:0] sec1 = 0, sec2 = 0;
  integer   tramas = 0;

  task enviar_byte(input [7:0] v);
    integer i;
    begin
      rx_mandos = 0;
      #(BIT_NS);
      for (i = 0; i < 8; i = i + 1) begin
        rx_mandos = v[i];
        #(BIT_NS);
      end
      rx_mandos = 1;
      #(BIT_NS);
    end
  endtask

  task enviar_trama(input [7:0] jug, input [7:0] sec, input [7:0] x, input [7:0] y,
                    input [7:0] bot, input [7:0] atq);
    begin
      enviar_byte(8'hAA);
      enviar_byte(jug);
      enviar_byte(sec);
      enviar_byte(x);
      enviar_byte(y);
      enviar_byte(bot);
      enviar_byte(atq);
      enviar_byte(jug ^ sec ^ x ^ y ^ bot ^ atq);
      tramas = tramas + 1;
    end
  endtask

  always begin
    #(CUADRO_NS * 2);   // 30 tramas por segundo de cada mando
    if (mandos_on) begin
      sec1 = sec1 + 1;
      enviar_trama(8'd1, sec1, j1x, j1y, j1b, j1a);
      sec2 = sec2 + 1;
      enviar_trama(8'd2, sec2, j2x, j2y, j2b, j2a);
    end
  end

  // ===========================================================================
  // MAX98357A: decodifica el I2S (canal izquierdo) y mide el tono
  //   Trama de 32 BCLK: {muestra, 8'h00} izquierda y lo mismo derecha, MSB primero.
  //   LRCLK cambia un BCLK antes del MSB.
  // ===========================================================================
  reg        lr_antes = 0;
  integer    nbit = 99;
  reg  [7:0] m;
  reg signed [7:0] muestra;
  integer    cruces = 0, muestras = 0, amp = 0, amp_max = 0, signo_antes = 0;
  real       t_primer = 0, t_ultimo = 0;
  always @(posedge bclk) if (resetn) begin
    if (lrclk != lr_antes) begin
      lr_antes = lrclk;
      nbit = 0;
    end else begin
      if (nbit < 8) m[7-nbit] = din;
      if (nbit == 7 && lrclk == 1'b0) begin   // muestra izquierda completa
        muestra = m;
        muestras = muestras + 1;
        if (muestra != 0) begin
          if ((muestra > 0 ? 1 : -1) != signo_antes && signo_antes != 0) begin
            if (cruces == 0) t_primer = $realtime;
            t_ultimo = $realtime;
            cruces = cruces + 1;
          end
          signo_antes = (muestra > 0) ? 1 : -1;
          amp = (muestra > 0) ? muestra : -muestra;
          if (amp > amp_max) amp_max = amp;
        end
      end
      nbit = nbit + 1;
    end
  end

  // Escrituras del procesador al audio
  reg [15:0] freq_escrita = 0;
  always @(posedge clk) if (uut.cs_audio && uut.wr) begin
    case (uut.mem_addr[3:2])
      2'd0: freq_escrita = uut.mem_wdata[15:0];
      2'd1: $display("[%0d ms] AUDIO VOL = %0d", $time / 1000000, uut.mem_wdata[6:0]);
      2'd2: begin
        if (uut.mem_wdata[0]) begin
          $display("[%0d ms] AUDIO suena FREQ = %0d (se espera %0d Hz)", $time / 1000000,
                   freq_escrita, (freq_escrita * 46875) >> 16);
          cruces = 0; signo_antes = 0; amp_max = 0;
        end else begin
          medir_tono();
          $display("[%0d ms] AUDIO silencio", $time / 1000000);
        end
      end
    endcase
  end

  task medir_tono;
    begin
      if (cruces > 2)
        $display("            medido en el I2S: %0d Hz, amplitud maxima %0d, al final %0d",
                 $rtoi((cruces - 1) / 2.0 / ((t_ultimo - t_primer) * 1.0e-9) + 0.5), amp_max, amp);
      else
        $display("            en el I2S: sin tono");
    end
  endtask

  // ===========================================================================
  // Flash SPI (modelo del banco del G2, modo 0): responde el comando 0x03
  // ===========================================================================
  reg [7:0]  flash_mem[0:255];
  integer    sube = 0, kk;
  reg [7:0]  s_shift = 0, s_cmd = 0;
  reg [23:0] s_addr = 0;
  initial for (kk = 0; kk < 256; kk = kk + 1) flash_mem[kk] = kk ^ 8'h5A;
  always @(negedge spi_cs_n) begin
    sube = 0; s_shift = 0; s_cmd = 0; s_addr = 0; spi_miso <= 0;
  end
  always @(posedge spi_sclk) if (!spi_cs_n) begin
    s_shift = {s_shift[6:0], spi_mosi};
    sube = sube + 1;
    if ((sube % 8) == 0) case (sube / 8)
      1: s_cmd = s_shift;
      2: s_addr[23:16] = s_shift;
      3: s_addr[15:8] = s_shift;
      4: s_addr[7:0] = s_shift;
      default: ;
    endcase
  end
  always @(negedge spi_sclk) if (!spi_cs_n) begin
    if (s_cmd == 8'h03 && sube >= 32) begin
      kk = sube - 32;
      spi_miso <= flash_mem[(s_addr[7:0] + (kk / 8)) & 8'hFF][7 - (kk % 8)];
    end else spi_miso <= 0;
  end

  // ===========================================================================
  // Escenarios
  // ===========================================================================
  reg [8*16-1:0] escenario;

  task cuadros(input integer n);
    begin
      #(CUADRO_NS * n);
    end
  endtask

  task oprimir_boton_consola;
    begin
      botones[0] = 1;
      cuadros(3);
      botones[0] = 0;
      cuadros(2);
    end
  endtask

  initial begin
    if (!$value$plusargs("escenario=%s", escenario)) escenario = "pruebas";
    #2000 resetn = 1;

    if (escenario == "pruebas") begin
      // Programa de pruebas del G6 (arranca en la prueba 1)
      $display("Escenario: pruebas del G6 en la consola completa");
      mandos_on = 1;
      cuadros(4);
      guardar_panel("pruebas_1_pantalla");
      oprimir_boton_consola();                // pasa a la prueba 2
      j1x = 8'd100; j1y = 8'd100; j1b = 1;   // J1 a la derecha y arriba, botón
      j2x = 8'h9C;  j2a = 1;                  // J2 a la izquierda (-100), golpe
      botones[2] = 1;                         // un botón de la consola oprimido
      cuadros(6);
      guardar_panel("pruebas_2_entradas");
      $display("        tramas enviadas %0d; STATUS de mandos %b", tramas, uut.mandos.status);
      botones[2] = 0; j1b = 0; j2a = 0;
      oprimir_boton_consola();                // pasa a la prueba 3: sonido
      cuadros(20);
      guardar_panel("pruebas_3_sonido");

    end else if (escenario == "juego") begin
      // Juego del G6
      $display("Escenario: juego del G6 en la consola completa");
      cuadros(3);
      guardar_panel("juego_1_inicio_sin_mandos");
      mandos_on = 1;
      cuadros(5);
      guardar_panel("juego_2_inicio_con_mandos");
      j1b = 1;                                // J1 oprime el botón: empieza
      cuadros(4);
      j1b = 0;
      j1x = 8'd127;                           // J1 corre a la derecha
      j2x = 8'h81;                            // J2 corre a la izquierda (-127)
      cuadros(14);
      j2a = 1;                                // J2 mueve el mando: golpe
      cuadros(10);
      guardar_panel("juego_3_pelea");

    end else begin
      // Diagnóstico de la consola (firmware/consola.c)
      $display("Escenario: diagnostico (consola.c)");
      mandos_on = 1;
      j1x = 8'd10; j1y = 8'hF6; j1b = 1;
      botones[1] = 1;
      #(330_000_000);                         // pitido, pantalla, flash y la primera lectura de mandos
      guardar_panel("consola_barras");
    end

    $display("Fin: %0d ciclos simulados", ciclo);
    $finish;
  end
endmodule
