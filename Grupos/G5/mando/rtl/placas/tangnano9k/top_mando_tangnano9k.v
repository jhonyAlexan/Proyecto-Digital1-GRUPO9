// top_mando_tangnano9k: el mando completo en la Tang Nano 9K.
//   S1: reset.   S2: golpe de prueba (sirve aunque la IMU no esté conectada).
//   LED 0: comunicación con la ESP32-C3     LED 1: golpe (IMU o S2)
//   LED 2: botón del joystick               LED 3: cambia cada 50 tramas (unas 2 veces por segundo)
//   LED 4: X > +32 (derecha)                LED 5: X < -32 (izquierda)
// Para el mando del jugador 2: make syn JUGADOR=2 (el Makefile cambia este parámetro sin
// editar el archivo). En el programa de la C3 también va JUGADOR 2.
module top_mando_tangnano9k #(
    parameter [3:0] JUGADOR       = 4'd1,
    parameter [0:0] INVERTIR_EJES = 1'b0,   // make syn INVERTIR=1: ejes invertidos (sección 8.5)
    parameter [0:0] USAR_CLICK    = 1'b1    // make syn CLICK=0: sin el click de la palanca (sección 8.5)
) (
    input  wire       clk,       // 27 MHz (pin 52)
    input  wire       btn_s1,    // S1, reset: vale 0 al presionar (pin 4)
    input  wire       btn_s2,    // S2, golpe de prueba: vale 0 al presionar (pin 3)
    input  wire       uart_rx,   // desde GPIO21 (TX) de la ESP32-C3 (pin 30)
    output wire       uart_tx,   // hacia GPIO20 (RX) de la ESP32-C3 (pin 29)
    output wire       sclk,      // BMI160 (pin 25)
    output wire       mosi,      // BMI160 (pin 26)
    input  wire       miso,      // BMI160 (pin 27)
    output wire       cs_n,      // BMI160 (pin 28)
    output wire [5:0] led        // LEDs de la tarjeta: 0 = encendido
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

    // ------------------------------------------------------------------ mando
    wire [7:0] eje_x, eje_y;
    wire       boton, golpe, comunicacion_ok, trama;

    mando #(.CLK_HZ(27_000_000), .JUGADOR(JUGADOR),
            .INVERTIR_EJES(INVERTIR_EJES), .USAR_CLICK(USAR_CLICK)) u_mando (
        .clk(clk), .rst(rst),
        .uart_rx(uart_rx), .uart_tx(uart_tx),
        .sclk(sclk), .mosi(mosi), .miso(miso), .cs_n(cs_n),
        .golpe_prueba(!s2_sync[1]), .boton_prueba(1'b0),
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
endmodule
