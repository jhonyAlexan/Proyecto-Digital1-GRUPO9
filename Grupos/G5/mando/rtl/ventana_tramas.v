// ventana_tramas: decide cuándo sale la trama del empaquetador hacia la ESP32-C3.
//
// La FPGA del mando usa un solo cable hacia la ESP32-C3 para dos cosas: la solicitud '?'
// del joystick (cada 10 ms) y la trama de 8 bytes del empaquetador. Si las dos salen a la
// vez, los bytes se mezclan. Este módulo mira la línea de la solicitud y da un pulso en
// disparo RETARDO ciclos después de que empieza cada '?'. Con 10 ms entre solicitudes,
// 5 ms de retardo y 0,7 ms por trama, la trama nunca toca a una solicitud.
//
// El comienzo de un '?' es una bajada de la línea después de estar en 1 al menos
// REPOSO_MIN ciclos. Dentro del byte 0x3F hay otra bajada (del bit 5 al bit 6), pero
// llega después de solo seis bits en 1, así que no cuenta.
module ventana_tramas #(
    parameter integer CLK_HZ     = 27_000_000,
    parameter integer BAUD       = 115_200,
    parameter integer RETARDO    = CLK_HZ / 200,             // 5 ms después de cada '?'
    parameter integer REPOSO_MIN = 10 * (CLK_HZ / BAUD)      // un byte completo en reposo
) (
    input  wire clk,
    input  wire rst,
    input  wire linea,          // salida del transmisor de la solicitud (1 = reposo)
    output reg  disparo         // pulso de un ciclo: ya puede salir una trama
);
    localparam integer WA = $clog2(REPOSO_MIN + 1);
    localparam integer WR = $clog2(RETARDO + 1);

    reg          linea_ant;
    reg [WA-1:0] alto;          // ciclos seguidos con la línea en 1 (se detiene en REPOSO_MIN)
    reg [WR-1:0] cuenta;
    reg          esperando;

    always @(posedge clk) begin
        if (rst) begin
            linea_ant <= 1'b1;
            alto      <= 0;
            cuenta    <= 0;
            esperando <= 1'b0;
            disparo   <= 1'b0;
        end else begin
            disparo   <= 1'b0;
            linea_ant <= linea;

            if (!linea)
                alto <= 0;
            else if (alto != REPOSO_MIN)
                alto <= alto + 1'b1;

            if (linea_ant && !linea && alto == REPOSO_MIN) begin
                esperando <= 1'b1;                 // empezó un '?'
                cuenta    <= RETARDO - 1;
            end else if (esperando) begin
                if (cuenta == 0) begin
                    esperando <= 1'b0;
                    disparo   <= 1'b1;
                end else begin
                    cuenta <= cuenta - 1'b1;
                end
            end
        end
    end
endmodule
