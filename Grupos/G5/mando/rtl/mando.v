// mando: la FPGA de un mando completo. Junta el joystick (G5), la IMU (G3) y el
// empaquetador (G1), y comparte con ellos los cables hacia la ESP32-C3.
//
//   ESP32-C3 --uart_rx-->  joystick_mando  --eje_x, eje_y, boton--+
//   ESP32-C3 <--'?'------  (cada 10 ms)                           |
//                                                                 v
//   BMI160 <--SPI-->       imu_golpe  --golpe--------------->  empaquetador --> trama de 8 bytes
//                                                                 ^
//   ventana_tramas: 5 ms después de cada '?' ---disparo-----------+
//
//   uart_tx = línea de la solicitud AND línea de las tramas. Las dos reposan en 1 y nunca
//   transmiten a la vez (ventana_tramas), así que en el cable sale la que esté activa.
//
// Trama hacia la ESP32-C3 (la reenvía por ESP-NOW a la consola sin cambiarla):
//   AA, jugador, secuencia, X, Y, botón (bit 0), golpe (bit 0), XOR de los bytes 1 a 6.
module mando #(
    parameter integer CLK_HZ            = 27_000_000,
    parameter integer BAUD              = 115_200,
    parameter [3:0]   JUGADOR           = 4'd1,               // 1 o 2: el número de este mando
    parameter [0:0]   INVERTIR_EJES     = 1'b0,   // 1: la trama lleva -X y -Y, para una palanca montada al revés (sección 8.5)
    parameter [0:0]   USAR_CLICK        = 1'b1,   // 0: se ignora el click de la palanca y el escudo queda solo en el botón B (sección 8.5)
    parameter integer PERIODO_SOLICITUD = CLK_HZ / 100,       // un '?' cada 10 ms
    parameter integer RETARDO_TRAMA     = CLK_HZ / 200,       // la trama sale 5 ms después
    // IMU (los valores por defecto son los del G3)
    parameter integer IMU_ARRANQUE      = 1_350_000,
    parameter integer IMU_T_ACC         = 270_000,
    parameter integer IMU_T_GYR         = 2_430_000,
    parameter integer IMU_T_LECTURA     = 270_000,
    parameter [18:0]  UMBRAL_GOLPE      = 19'd10000,   // el G3 usaba 65000: en la PCB solo disparaba con un golpe muy fuerte (sección 8.4)
    parameter [23:0]  PULSO_GOLPE       = 24'd4_050_000,      // 150 ms
    parameter [23:0]  ESPERA_GOLPE      = 24'd2_700_000       // 100 ms antes de otro golpe
) (
    input  wire       clk,
    input  wire       rst,                 // 1 = reset
    // Cables hacia la ESP32-C3
    input  wire       uart_rx,             // desde GPIO21 (TX de la C3)
    output wire       uart_tx,             // hacia GPIO20 (RX de la C3)
    // SPI hacia el BMI160
    output wire       sclk,
    output wire       mosi,
    input  wire       miso,
    output wire       cs_n,
    // Golpe de prueba (por ejemplo, un botón de la placa), se suma al de la IMU
    input  wire       golpe_prueba,
    // Botón extra (el B de la PCB), se suma al botón del joystick
    input  wire       boton_prueba,
    // Estado, para los LEDs y el testbench
    output wire [7:0] eje_x,
    output wire [7:0] eje_y,
    output wire       boton,
    output wire       golpe,
    output wire       comunicacion_ok,
    output wire       trama                // pulso: empieza una trama
);
    wire rst_n = ~rst;

    // ------------------------------------------------------------- joystick (G5)
    wire tx_solicitud;
    wire boton_joystick;
    wire [7:0] x_palanca, y_palanca;   // lo que mandó la ESP32, antes de las opciones

    joystick_mando #(.CLK_HZ(CLK_HZ), .BAUD(BAUD), .PERIODO_CICLOS(PERIODO_SOLICITUD)) u_joystick (
        .clk(clk), .rst(rst),
        .uart_rx(uart_rx), .uart_tx(tx_solicitud),
        .dir(16'h0000), .leer(1'b0), .dato(), .listo(),
        .eje_x(x_palanca), .eje_y(y_palanca), .boton(boton_joystick), .nuevo_dato(),
        .comunicacion_ok(comunicacion_ok), .checksum_error()
    );

    // ------------------------------------------------------------------ IMU (G3)
    wire golpe_imu;

    imu_golpe #(.ARRANQUE(IMU_ARRANQUE), .T_ACC(IMU_T_ACC), .T_GYR(IMU_T_GYR),
                .T_LECTURA(IMU_T_LECTURA), .UMBRAL(UMBRAL_GOLPE),
                .PULSO(PULSO_GOLPE), .ESPERA(ESPERA_GOLPE)) u_imu (
        .clk(clk), .rst_n(rst_n),
        .sclk(sclk), .mosi(mosi), .miso(miso), .cs_n(cs_n),
        .golpe(golpe_imu), .muestra(), .energia()
    );

    assign golpe = golpe_imu | golpe_prueba;
    // Opciones de la prueba del 15 de diciembre (sección 8.5). Con los valores por defecto
    // no cambian nada. 0 - v es el negativo en complemento a 2: 70 pasa a -70 y -127 a 127.
    assign eje_x = INVERTIR_EJES ? 8'd0 - x_palanca : x_palanca;
    assign eje_y = INVERTIR_EJES ? 8'd0 - y_palanca : y_palanca;
    assign boton = (boton_joystick & USAR_CLICK) | boton_prueba;

    // ------------------------------------------------ cuándo sale la trama (G5)
    ventana_tramas #(.CLK_HZ(CLK_HZ), .BAUD(BAUD), .RETARDO(RETARDO_TRAMA)) u_ventana (
        .clk(clk), .rst(rst), .linea(tx_solicitud), .disparo(trama)
    );

    // ------------------------------------------------------- empaquetador (G1)
    wire [7:0] tx_data;
    wire       tx_start, tx_busy, tx_tramas;

    empaquetador #(.CLK_HZ(CLK_HZ), .USAR_DISPARO(1)) u_empaquetador (
        .clk(clk), .rst_n(rst_n),
        .jugador(JUGADOR), .x(eje_x), .y(eje_y), .punch(golpe), .shield(boton),
        .tx_data(tx_data), .tx_start(tx_start), .tx_busy(tx_busy),
        .disparo(trama)
    );

    uart_8n1 #(.CLK_HZ(CLK_HZ), .BAUD(BAUD)) u_uart_tramas (
        .clk(clk), .rst_n(rst_n),
        .tx_data(tx_data), .tx_start(tx_start), .tx(tx_tramas), .tx_busy(tx_busy),
        .rx(1'b1), .rx_data(), .rx_valid(), .rx_frame_err()
    );

    // ------------------------------------------------- un solo cable a la C3
    assign uart_tx = tx_solicitud & tx_tramas;
endmodule
