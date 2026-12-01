// top_mandos_tangnano9k: prueba de peripheral_mandos en la Tang Nano 9K, sin procesador.
// La ESP32 de la consola envía las tramas por uart_mandos y los LEDs muestran lo que llega.
// Lo único que depende de la placa es este archivo y tangnano9k.cst; el núcleo (rtl/) no cambia.
//
// LEDs (en la placa se encienden con 0; aquí se invierten una sola vez):
//   led[0] P1_VALID         led[3] punch de J1
//   led[1] P2_VALID         led[4] X de J1 fuera del centro (|X| > 40)
//   led[2] shield de J1     led[5] UART_ERROR o CHECKSUM_ERROR
module top_mandos_tangnano9k #(
    parameter integer CLK_HZ = 27_000_000,          // oscilador de la Tang Nano 9K
    parameter integer BAUD   = 115_200
) (
    input  wire       clk,
    input  wire       btn_rst_n,                    // botón S1, activo en bajo
    input  wire       uart_mandos,                  // TX de la ESP32 de la consola
    output wire [5:0] led
);
    // Reset: botón o encendido (~2,4 ms), soltado de forma síncrona
    reg [15:0] por = 16'd0;
    always @(posedge clk) if (!(&por)) por <= por + 1'b1;
    reg [1:0] rst_sh = 2'b11;
    always @(posedge clk) rst_sh <= {rst_sh[0], ~(btn_rst_n & (&por))};
    wire reset = rst_sh[1];

    wire [31:0] joy1, joy2;
    wire [3:0]  status;

    peripheral_mandos #(.CLK_HZ(CLK_HZ), .BAUD(BAUD)) mandos (
        .clk(clk), .reset(reset), .d_in(32'd0), .cs(1'b0), .addr(32'd0), .rd(1'b0), .wr(1'b0),
        .d_out(), .uart_rx(uart_mandos),
        .joy1_data(joy1), .joy2_data(joy2), .status(status));

    wire signed [7:0] x1 = joy1[7:0];
    wire fuera = (x1 > 8'sd40) || (x1 < -8'sd40);

    assign led = ~{status[3] | status[2], fuera, joy1[17], joy1[16], status[1], status[0]};
endmodule
