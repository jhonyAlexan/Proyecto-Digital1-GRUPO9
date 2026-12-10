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
// Al final compara lo que salió con lo esperado y escribe
//   RESULTADO: PASA (n comprobaciones)   o   RESULTADO: FALLA (k de n)
//
// Uso (desde projecto/consola). Para las pruebas, compilar con efectos de sonido
// cortos (8 cuadros), o la simulación tardaría horas en llegar al tercer tono:
//   make -C ../../Grupos/G6/pruebas clean
//   make -C ../../Grupos/G6/pruebas EXTRA=-DCUADROS_POR_EFECTO=8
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
  // Comprobaciones
  // ===========================================================================
  integer comprobaciones = 0, fallas = 0;
  task revisar(input cond, input [8*72-1:0] que);
    begin
      comprobaciones = comprobaciones + 1;
      if (cond === 1'b1) $display("  OK     %0s", que);
      else begin
        fallas = fallas + 1;
        $display("  FALLA  %0s", que);
      end
    end
  endtask

  // Lo que el procesador lee de los periféricos (el dato llega un ciclo después)
  reg        lect_pend = 0;
  reg [31:0] lect_dir = 0;
  reg [31:0] ult_status = 0, ult_joy1 = 0, frame_min = 32'hFFFFFFFF, frame_max = 0;
  integer    mult42 = 0, nflash = 0;
  reg [7:0]  flash_leidos[0:7];
  always @(posedge clk) begin
    if (lect_pend) begin
      case (lect_dir)
        32'h00420010: if (uut.mem_rdata == 32'd42) mult42 = mult42 + 1;
        32'h0045000C: begin
          if (nflash < 8) flash_leidos[nflash] = uut.mem_rdata[7:0];
          nflash = nflash + 1;
        end
        32'h00470008: ult_status = uut.mem_rdata;
        32'h00470000: ult_joy1 = uut.mem_rdata;
        32'h00440010: begin
          if (uut.mem_rdata < frame_min) frame_min = uut.mem_rdata;
          if (uut.mem_rdata > frame_max) frame_max = uut.mem_rdata;
        end
        default: ;
      endcase
    end
    lect_pend <= uut.rd;
    lect_dir  <= uut.mem_addr;
  end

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

  function [2:0] pix(input integer x, input integer y);
    pix = img[(y << 6) + x];
  endfunction

  // Cuántos píxeles de un color hay entre las filas y0 y y1
  function integer contar(input [2:0] color, input integer y0, input integer y1);
    integer x, y;
    begin
      contar = 0;
      for (y = y0; y <= y1; y = y + 1)
        for (x = 0; x < 64; x = x + 1)
          if (img[(y << 6) + x] == color) contar = contar + 1;
    end
  endfunction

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
  reg        sonando = 0;
  integer    tonos_n = 0, tonos_bien = 0;
  reg [15:0] tonos_freq[0:15];
  reg        tonos_ok[0:15];
  always @(posedge clk) if (uut.cs_audio && uut.wr) begin
    case (uut.mem_addr[3:2])
      2'd0: freq_escrita = uut.mem_wdata[15:0];
      2'd1: $display("[%0d ms] AUDIO VOL = %0d", $time / 1000000, uut.mem_wdata[6:0]);
      2'd2: begin
        if (uut.mem_wdata[0]) begin
          $display("[%0d ms] AUDIO suena FREQ = %0d (se espera %0d Hz)", $time / 1000000,
                   freq_escrita, (freq_escrita * 46875) >> 16);
          cruces = 0; signo_antes = 0; amp_max = 0;
          sonando = 1;
        end else begin
          medir_tono();
          sonando = 0;
          $display("[%0d ms] AUDIO silencio", $time / 1000000);
        end
      end
    endcase
  end

  // Mide el tono que acaba de sonar y lo compara: frecuencia a menos del 2 % de
  // FREQ · 46 875 / 65 536, amplitud 64 y, al apagar, la rampa hasta 16.
  task medir_tono;
    integer f;
    real esperada, error;
    reg bien;
    begin
      if (sonando && cruces > 2) begin
        f = $rtoi((cruces - 1) / 2.0 / ((t_ultimo - t_primer) * 1.0e-9) + 0.5);
        esperada = freq_escrita * 46875.0 / 65536.0;
        error = (f - esperada) / esperada;
        if (error < 0) error = -error;
        bien = (error < 0.02) && (amp_max == 64) && (amp == 16);
        $display("            medido en el I2S: %0d Hz (se esperan %0d), amplitud maxima %0d, al final %0d%0s",
                 f, $rtoi(esperada + 0.5), amp_max, amp, bien ? "" : "  <- NO COINCIDE");
        if (tonos_n < 16) begin
          tonos_freq[tonos_n] = freq_escrita;
          tonos_ok[tonos_n] = bien;
        end
        tonos_n = tonos_n + 1;
        if (bien) tonos_bien = tonos_bien + 1;
      end else if (sonando)
        $display("            en el I2S: sin tono  <- NO COINCIDE");
    end
  endtask

  // ¿Sonó bien el tono FREQ = fr? (busca entre los que ya sonaron)
  function tono_bien(input [15:0] fr);
    integer i;
    begin
      tono_bien = 0;
      for (i = 0; i < 16 && i < tonos_n; i = i + 1)
        if (tonos_freq[i] == fr && tonos_ok[i]) tono_bien = 1;
    end
  endfunction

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
  integer espera;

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
      revisar(pix(0, 0) == 7 && pix(63, 0) == 7 && pix(0, 63) == 7 && pix(63, 63) == 7,
              "prueba 1: marco blanco en las cuatro esquinas");
      revisar(pix(14, 20) == 1 && pix(21, 20) == 2 && pix(28, 20) == 3 && pix(35, 20) == 4 &&
              pix(42, 20) == 5 && pix(49, 20) == 6 && pix(56, 20) == 7,
              "prueba 1: barras de colores 1 a 7 en orden");
      revisar(pix(60, 4) == 1 && pix(3, 61) == 4 && pix(59, 61) == 2,
              "prueba 1: azul arriba a la derecha, rojo y verde abajo");
      oprimir_boton_consola();                // pasa a la prueba 2
      j1x = 8'd100; j1y = 8'd100; j1b = 1;   // J1 a la derecha y arriba, botón
      j2x = 8'h9C;  j2a = 1;                  // J2 a la izquierda (-100), golpe
      botones[2] = 1;                         // un botón de la consola oprimido
      cuadros(6);
      guardar_panel("pruebas_2_entradas");
      $display("        tramas enviadas %0d; STATUS de mandos %b", tramas, uut.mandos.status);
      revisar(ult_status[3:0] == 4'b0011, "mandos: STATUS = 0011 (J1 y J2 validos, sin errores)");
      revisar(pix(14, 12) == 2 && pix(46, 12) == 2, "prueba 2: J1 y J2 conectados (verde)");
      revisar(pix(16, 19) == 6, "prueba 2: punto de J1 arriba a la derecha (X = 100, Y = 100)");
      revisar(pix(36, 25) == 6, "prueba 2: punto de J2 a la izquierda (X = -100, Y = 0)");
      revisar(pix(28, 20) == 6, "prueba 2: B de J1 lleno (boton)");
      revisar(pix(60, 29) == 4, "prueba 2: M de J2 lleno (golpe)");
      revisar(pix(52, 52) == 6 && pix(36, 52) == 0, "prueba 2: solo el boton 3 de la consola oprimido");
      revisar(pix(36, 60) == 0 && pix(44, 60) == 0, "prueba 2: sin errores de UART ni de checksum");
      revisar(leds_ext[2] == 1'b1, "GPIO: el LED 2 repite el boton 3");
      botones[2] = 0; j1b = 0; j2a = 0;
      oprimir_boton_consola();                // pasa a la prueba 3: sonido
      for (espera = 0; espera < 60 && tonos_n < 3; espera = espera + 1) cuadros(1);
      guardar_panel("pruebas_3_sonido");
      revisar(tono_bien(16'd1230), "sonido: 880 Hz con amplitud 64 y rampa al apagar");
      revisar(tono_bien(16'd308), "sonido: 220 Hz con amplitud 64 y rampa al apagar");
      revisar(tono_bien(16'd154), "sonido: 110 Hz con amplitud 64 y rampa al apagar");

    end else if (escenario == "juego") begin
      // Juego del G6: arranca en el menu (PELEA o TRON)
      $display("Escenario: juego del G6 en la consola completa");
      cuadros(3);
      guardar_panel("juego_1_menu_sin_mandos");
      revisar(pix(25, 48) == 4 && pix(47, 48) == 4, "juego: menu sin tramas, J1 y J2 en rojo");
      revisar(pix(8, 12) == 7 && pix(8, 28) == 1, "juego: menu con PELEA marcada");
      mandos_on = 1;
      cuadros(5);
      guardar_panel("juego_2_menu_con_mandos");
      revisar(pix(25, 48) == 2 && pix(47, 48) == 2, "juego: menu con tramas, J1 y J2 en verde");
      j1b = 1;                                // J1 oprime el botón: empieza la pelea
      cuadros(4);
      j1b = 0;
      j1x = 8'd127;                           // J1 corre a la derecha
      j2x = 8'h81;                            // J2 corre a la izquierda (-127)
      cuadros(14);
      j2a = 1;                                // J2 mueve el mando: golpe
      cuadros(10);
      guardar_panel("juego_3_pelea");
      revisar(tono_bien(16'd1230), "juego: al empezar suena 880 Hz con la rampa al apagar");
      revisar(pix(2, 8) == 1 && pix(8, 8) == 1 && pix(46, 8) == 4 && pix(52, 8) == 4,
              "juego: partida empezada, 3 vidas de cada uno en el marcador");
      revisar(contar(1, 30, 47) > 20 && contar(4, 30, 47) > 20, "juego: el robot y el caballero en la isla");

    end else begin
      // Diagnóstico de la consola (firmware/consola.c)
      $display("Escenario: diagnostico (consola.c)");
      mandos_on = 1;
      j1x = 8'd10; j1y = 8'hF6; j1b = 1;
      botones[1] = 1;
      #(330_000_000);                         // pitido, pantalla, flash y la primera lectura de mandos
      guardar_panel("consola_barras");
      revisar(mult42 > 0, "MULT: 7 x 6 = 42");
      revisar(tono_bien(16'd615), "AUDIO: 440 Hz con amplitud 64 y rampa al apagar");
      revisar(pix(4, 32) == 0 && pix(12, 32) == 1 && pix(20, 32) == 2 && pix(28, 32) == 3 &&
              pix(36, 32) == 4 && pix(44, 32) == 5 && pix(52, 32) == 6 && pix(60, 32) == 7,
              "PANTALLA: 8 barras de colores");
      revisar(pix(4, 0) == 7 && pix(4, 63) == 7 && pix(0, 32) == 7 && pix(63, 32) == 7,
              "PANTALLA: marco blanco");
      revisar(frame_max > frame_min, "PANTALLA: FRAME avanza");
      revisar(nflash >= 8 && flash_leidos[0] == 8'h5A && flash_leidos[1] == 8'h5B &&
              flash_leidos[2] == 8'h58 && flash_leidos[7] == 8'h5D,
              "FLASH: los 8 primeros bytes del modelo (0x5A, 0x5B, 0x58 ... 0x5D)");
      revisar(ult_status[1:0] == 2'b11, "MANDOS: STATUS con J1 y J2 validos");
      revisar(ult_joy1[7:0] == 8'h0A && ult_joy1[15:8] == 8'hF6 && ult_joy1[16] == 1'b1,
              "MANDOS: J1 con X = 10, Y = -10 y el boton");
      revisar(leds_ext[1] == 1'b1, "GPIO: el LED 1 repite el boton 2");
    end

    $display("Fin: %0d ciclos simulados", ciclo);
    if (fallas == 0 && comprobaciones > 0)
      $display("RESULTADO: PASA (%0d comprobaciones)", comprobaciones);
    else
      $display("RESULTADO: FALLA (%0d de %0d comprobaciones)", fallas, comprobaciones);
    $finish;
  end
endmodule
