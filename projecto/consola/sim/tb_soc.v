// =============================================================================
// tb_soc.v — Testbench del SoC completo
//
// Qué hace:
//   1. Genera el reloj y el reset.
//   2. Ejecuta el programa que esté en firmware.hex.
//   3. "Escucha" la línea TXD de la UART y escribe en la terminal cada carácter
//      que el programa envía, igual que un terminal serial conectado a la tarjeta.
//
// En simulación la UART funciona mucho más rápido que en la tarjeta (BAUD alto)
// para no esperar millones de ciclos. El programa en C es exactamente el mismo.
//
// Opciones (se pasan con make sim ARGS="..."):
//   +ciclos=N      ciclos máximos a simular (por defecto 2 000 000). La simulación
//                  también termina si la UART lleva 100 000 ciclos sin enviar nada.
//   +vcd           guarda formas de onda en build/tb_soc.vcd (primeros ciclos)
//   +botones=N     valor de los pulsadores, por ejemplo +botones=1
//   +mandos        envía por RX_MANDOS una trama de cada jugador (para PROG=mandos)
// =============================================================================
`timescale 1ns / 1ns

module tb_soc;

  localparam integer CLK_FREQ   = 25_000_000;
  localparam integer BAUD       = CLK_FREQ / 32;            // UART rápida solo en simulación
  localparam integer BIT_CICLOS = 16 * (CLK_FREQ / BAUD / 16);  // ciclos de reloj por bit
  localparam integer DUMP_CICLOS = 20_000;                  // ciclos guardados en el VCD

  reg        clk = 0;
  reg        resetn = 0;
  reg  [3:0] botones = 0;
  reg        rx_mandos = 1;  // UART de los mandos: 1 = reposo
  wire       txd;
  wire [7:0] leds_ext;
  wire       led;

  SOC #(
      .CLK_FREQ(CLK_FREQ),
      .BAUD    (BAUD),
      .BAUD_MANDOS(BAUD)       // mandos también rápidos en simulación
  ) uut (
      .clk     (clk),
      .resetn  (resetn),
      .LEDS    (led),
      .RXD     (1'b1),       // nadie le envía datos al SoC
      .TXD     (txd),
      .RX_MANDOS(rx_mandos),
      .BOTONES (botones),
      .LEDS_EXT(leds_ext)
  );

  // Reloj de 25 MHz: periodo de 40 ns
  always #20 clk = ~clk;

  // ---------------------------------------------------- Control del tiempo ---
  integer ciclos_max;
  integer ciclo = 0;
  integer valor;
  always @(posedge clk) ciclo <= ciclo + 1;

  // ------------------------------------------------- Receptor UART del PC ---
  integer i;
  reg [7:0] caracter;
  integer caracteres = 0;
  integer ultimo = 0;     // ciclo en que llegó el último carácter
  always begin
    @(negedge txd);                         // bit de inicio
    repeat (BIT_CICLOS / 2) @(posedge clk); // ir a la mitad del bit
    for (i = 0; i < 8; i = i + 1) begin
      repeat (BIT_CICLOS) @(posedge clk);
      caracter[i] = txd;                    // primero llega el bit menos significativo
    end
    repeat (BIT_CICLOS) @(posedge clk);     // bit de parada
    $write("%c", caracter);
    $fflush;
    caracteres = caracteres + 1;
    ultimo = ciclo;
  end

  // ------------------------------------- ESP32 de la consola (mandos G1) ---
  // Envía tramas de 8 bytes [0xAA, jugador, secuencia, X, Y, shield, punch, XOR]
  // a la misma velocidad que la UART del SoC en simulación.
  task mandos_byte(input [7:0] b);
    integer k;
    begin
      rx_mandos = 0;                 repeat (BIT_CICLOS) @(posedge clk);
      for (k = 0; k < 8; k = k + 1) begin
        rx_mandos = b[k];            repeat (BIT_CICLOS) @(posedge clk);
      end
      rx_mandos = 1;                 repeat (BIT_CICLOS) @(posedge clk);
    end
  endtask

  task mandos_trama(input [7:0] jug, seq, x, y, sh, pu);
    begin
      mandos_byte(8'hAA); mandos_byte(jug); mandos_byte(seq); mandos_byte(x);
      mandos_byte(y); mandos_byte(sh); mandos_byte(pu); mandos_byte(jug ^ seq ^ x ^ y ^ sh ^ pu);
    end
  endtask

  initial begin
    if ($test$plusargs("mandos")) begin
      repeat (200) @(posedge clk);
      mandos_trama(8'd1, 8'd7,   8'h9C, 8'h32, 8'd1, 8'd0);  // J1: X=-100 Y=+50 shield
      mandos_trama(8'd2, 8'd200, 8'h7F, 8'h81, 8'd0, 8'd1);  // J2: X=+127 Y=-127 punch
    end
  end

  initial begin
    if (!$value$plusargs("ciclos=%d", ciclos_max)) ciclos_max = 2_000_000;
    if ($value$plusargs("botones=%d", valor)) botones = valor;
    if ($test$plusargs("vcd")) begin
      $dumpfile("build/tb_soc.vcd");
      $dumpvars(0, tb_soc);
    end

    $display("=== Simulacion del SoC: salida de la UART ===");
    repeat (10) @(posedge clk);
    resetn = 1;                             // soltar el reset: el CPU arranca en 0x0

    if ($test$plusargs("vcd")) begin
      repeat (DUMP_CICLOS) @(posedge clk);
      $dumpoff;
    end

    wait (ciclo >= ciclos_max || (caracteres > 0 && ciclo - ultimo > 100_000));
    $display("\n=== Fin: %0d ciclos simulados, %0d caracteres recibidos, LEDS_EXT = %b ===",
             ciclo, caracteres, leds_ext);
    $finish;
  end

endmodule
