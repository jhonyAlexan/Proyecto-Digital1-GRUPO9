// top_mando_pcb: el mando completo en la PCB v1 del G5 (la Tang Nano 9K va en su zócalo).
// Es el mismo mando de la protoboard (placas/tangnano9k) más lo que agrega la PCB:
//   Botón A (SW2 y J5, pin 38): se suma al golpe, igual que S2 de la Tang.
//   Botón B (SW3 y J6, pin 37): se suma al botón del joystick.
//   LED de la tapa (D3 por R3, pin 36), encendido = 1:
//     encendido fijo    hay comunicación con la ESP32-C3
//     se apaga          mientras haya golpe o botón (muestra que A, B, el joystick y la IMU responden)
//     parpadea          no hay comunicación con la ESP32-C3
// Los LEDs de la Tang Nano 9K hacen lo mismo que en la protoboard:
//   LED 0: comunicación con la ESP32-C3     LED 1: golpe (IMU, S2 o A)
//   LED 2: botón (joystick o B)             LED 3: cambia cada 50 tramas (unas 2 veces por segundo)
//   LED 4: X > +32 (derecha)                LED 5: X < -32 (izquierda)
// Para el mando del jugador 2: make syn JUGADOR=2 (el Makefile cambia este parámetro).
module top_mando_pcb #(
    parameter [3:0] JUGADOR       = 4'd1,
    parameter [0:0] INVERTIR_EJES = 1'b0,   // make syn INVERTIR=1: ejes invertidos (sección 8.5)
    parameter [0:0] USAR_CLICK    = 1'b1    // make syn CLICK=0: sin el click de la palanca (sección 8.5)
) (
    input  wire       clk,       // 27 MHz (pin 52)
    input  wire       btn_s1,    // S1 de la Tang, reset: vale 0 al presionar (pin 4)
    input  wire       btn_s2,    // S2 de la Tang, golpe de prueba: vale 0 al presionar (pin 3)
    input  wire       btn_a,     // botón A de la PCB: vale 0 al presionar (pin 38)
    input  wire       btn_b,     // botón B de la PCB: vale 0 al presionar (pin 37)
    input  wire       uart_rx,   // desde GPIO21 (TX) de la ESP32-C3 (pin 30)
    output wire       uart_tx,   // hacia GPIO20 (RX) de la ESP32-C3 (pin 29)
    output wire       sclk,      // SCL del BMI160 (pin 25)
    output wire       mosi,      // SDA del BMI160 (pin 26)
    input  wire       miso,      // SAO del BMI160 (pin 27)
    output wire       cs_n,      // CS del BMI160 (pin 28)
    output wire [5:0] led,       // LEDs de la Tang: 0 = encendido
    output wire       led_tapa   // LED de la tapa: 1 = encendido (pin 36)
);
    // ------------------------------------------------------------------ reset
    // rst vale 1 durante 16 ciclos al encender y mientras S1 esté presionado.
    reg [1:0] s1_sync  = 2'b11;
    reg [1:0] s2_sync  = 2'b11;
    reg [3:0] arranque = 4'd0;
    reg       rst      = 1'b1;

    always @(posedge clk) begin
        s1_sync <= {s1_sync[0], btn_s1};
        s2_sync <= {s2_sync[0], btn_s2};
        if (!s1_sync[1]) begin
            arranque <= 4'd0;
            rst      <= 1'b1;
        end else if (arranque != 4'd15) begin
            arranque <= arranque + 1'b1;
            rst      <= 1'b1;
        end else begin
            rst      <= 1'b0;
        end
    end

    // ------------------------------------------------------------ botones A y B
    // Antirrebote de 10 ms: un toque cuenta una sola vez.
    wire a_presionado, b_presionado;

    antirrebote #(.CICLOS(270_000)) u_boton_a (.clk(clk), .entrada(btn_a), .presionado(a_presionado));
    antirrebote #(.CICLOS(270_000)) u_boton_b (.clk(clk), .entrada(btn_b), .presionado(b_presionado));

    // ------------------------------------------------------------------ mando
    wire [7:0] eje_x, eje_y;
    wire       boton, golpe, comunicacion_ok, trama;

    mando #(.CLK_HZ(27_000_000), .JUGADOR(JUGADOR),
            .INVERTIR_EJES(INVERTIR_EJES), .USAR_CLICK(USAR_CLICK)) u_mando (
        .clk(clk), .rst(rst),
        .uart_rx(uart_rx), .uart_tx(uart_tx),
        .sclk(sclk), .mosi(mosi), .miso(miso), .cs_n(cs_n),
        .golpe_prueba(!s2_sync[1] | a_presionado),
        .boton_prueba(b_presionado),
        .eje_x(eje_x), .eje_y(eje_y), .boton(boton), .golpe(golpe),
        .comunicacion_ok(comunicacion_ok), .trama(trama)
    );

    // ------------------------------------------------------------------ LEDs
    reg [5:0] tramas  = 6'd0;
    reg       latido  = 1'b0;

    always @(posedge clk) begin
        if (rst) begin
            tramas <= 6'd0;
            latido <= 1'b0;
        end else if (trama) begin
            if (tramas == 6'd49) begin
                tramas <= 6'd0;
                latido <= ~latido;
            end else tramas <= tramas + 1'b1;
        end
    end

    wire derecha   = ($signed(eje_x) >  8'sd32);
    wire izquierda = ($signed(eje_x) < -8'sd32);

    assign led = ~{izquierda, derecha, latido, boton, golpe, comunicacion_ok};

    // ------------------------------------------------------------ LED de la tapa
    // lento[23] cambia cada 2^23 ciclos (0,31 s): parpadea 1,6 veces por segundo.
    reg [23:0] lento = 24'd0;

    always @(posedge clk) lento <= lento + 1'b1;

    assign led_tapa = comunicacion_ok ? !(golpe | boton) : lento[23];
endmodule
