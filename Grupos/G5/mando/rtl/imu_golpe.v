// imu_golpe: la IMU del mando lista para integrar. Configura el BMI160 por SPI, lee el
// giroscopio y el acelerómetro unas 100 veces por segundo y entrega golpe.
//
// La secuencia es la del top.v del G3 (Grupos/G3/IMU_Probado_FPGA), sin la UART hacia el
// PC ni los LEDs, que eran de su prueba:
//   1. Espera ARRANQUE ciclos (50 ms) a que el sensor encienda.
//   2. Lee el registro 0x7F: con ese acceso el BMI160 pasa a modo SPI.
//   3. Escribe 0x11 en CMD (0x7E): acelerómetro normal. Espera T_ACC (10 ms).
//   4. Escribe 0x15 en CMD: giroscopio normal. Espera T_GYR (90 ms).
//   5. Lee los 12 registros de 0x0C a 0x17 (GX, GY, GZ, AX, AY, AZ; byte bajo primero),
//      uno por transferencia, avisa al detector y espera T_LECTURA (10 ms). Repite.
// Los tiempos son parámetros para poder acortarlos en simulación.
module imu_golpe #(
    parameter integer        ARRANQUE  = 1_350_000,   // 50 ms a 27 MHz
    parameter integer        T_ACC     = 270_000,     // 10 ms
    parameter integer        T_GYR     = 2_430_000,   // 90 ms
    parameter integer        T_LECTURA = 270_000,     // 10 ms entre muestras
    parameter [18:0]         UMBRAL    = 19'd65000,   // valores del detector del G3
    parameter [23:0]         PULSO     = 24'd4_050_000,
    parameter [23:0]         ESPERA    = 24'd2_700_000
) (
    input  wire        clk,
    input  wire        rst_n,
    // SPI hacia el BMI160
    output wire        sclk,
    output wire        mosi,
    input  wire        miso,
    output wire        cs_n,
    // Resultado
    output wire        golpe,         // 1 durante PULSO ciclos después de un golpe
    output reg         muestra,       // pulso: se leyeron los 12 registros
    output wire [18:0] energia        // la medida que el detector compara con UMBRAL
);
    reg        spi_start;
    reg [15:0] spi_tx;
    wire [7:0] spi_rx;
    wire       spi_done;

    spi_master u_spi (
        .clk(clk), .rst_n(rst_n),
        .start(spi_start), .tx_data(spi_tx),
        .rx_data(spi_rx), .done(spi_done),
        .sclk(sclk), .mosi(mosi), .miso(miso), .cs_n(cs_n)
    );

    localparam [3:0] S_ARRANQUE = 4'd0, S_DUMMY  = 4'd1,
                     S_ACC      = 4'd2, S_ACC_E  = 4'd3,
                     S_GYR      = 4'd4, S_GYR_E  = 4'd5,
                     S_PEDIR    = 4'd6, S_LEER   = 4'd7,
                     S_ESPERA   = 4'd8;

    reg [3:0]  estado;
    reg [23:0] timer;
    reg [3:0]  idx;
    reg [95:0] datos;

    wire signed [15:0] gx = {datos[87:80], datos[95:88]};
    wire signed [15:0] gy = {datos[71:64], datos[79:72]};
    wire signed [15:0] gz = {datos[55:48], datos[63:56]};
    wire signed [15:0] ax = {datos[39:32], datos[47:40]};
    wire signed [15:0] ay = {datos[23:16], datos[31:24]};
    wire signed [15:0] az = {datos[7:0],   datos[15:8]};

    detector_golpe #(.UMBRAL_GOLPE(UMBRAL), .PULSO_ALTO_CLK(PULSO), .COOLDOWN_CLK(ESPERA)) u_det (
        .clk(clk), .rst_n(rst_n), .sample_valid(muestra),
        .gx(gx), .gy(gy), .gz(gz), .ax(ax), .ay(ay), .az(az),
        .golpe_out(golpe), .energia_out(energia)
    );

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            estado    <= S_ARRANQUE;
            timer     <= 24'd0;
            spi_start <= 1'b0;
            spi_tx    <= 16'h0000;
            idx       <= 4'd0;
            datos     <= 96'd0;
            muestra   <= 1'b0;
        end else begin
            spi_start <= 1'b0;
            muestra   <= 1'b0;

            case (estado)
                S_ARRANQUE: if (timer == ARRANQUE) begin
                    timer     <= 24'd0;
                    spi_tx    <= 16'hFF00;            // leer 0x7F: el BMI160 pasa a SPI
                    spi_start <= 1'b1;
                    estado    <= S_DUMMY;
                end else timer <= timer + 1'b1;

                S_DUMMY: if (spi_done) estado <= S_ACC;

                S_ACC: begin
                    spi_tx    <= 16'h7E11;            // CMD: acelerómetro normal
                    spi_start <= 1'b1;
                    estado    <= S_ACC_E;
                end

                S_ACC_E: if (spi_done) timer <= 24'd1;
                else if (timer != 0) begin
                    if (timer == T_ACC) begin
                        timer  <= 24'd0;
                        estado <= S_GYR;
                    end else timer <= timer + 1'b1;
                end

                S_GYR: begin
                    spi_tx    <= 16'h7E15;            // CMD: giroscopio normal
                    spi_start <= 1'b1;
                    estado    <= S_GYR_E;
                end

                S_GYR_E: if (spi_done) timer <= 24'd1;
                else if (timer != 0) begin
                    if (timer == T_GYR) begin
                        timer  <= 24'd0;
                        idx    <= 4'd0;
                        estado <= S_PEDIR;
                    end else timer <= timer + 1'b1;
                end

                S_PEDIR: begin                        // leer el registro 0x0C + idx
                    spi_tx    <= {1'b1, 7'h0C + {3'd0, idx}, 8'h00};
                    spi_start <= 1'b1;
                    estado    <= S_LEER;
                end

                S_LEER: if (spi_done) begin
                    datos <= {datos[87:0], spi_rx};
                    if (idx == 4'd11) begin
                        muestra <= 1'b1;
                        timer   <= 24'd0;
                        estado  <= S_ESPERA;
                    end else begin
                        idx    <= idx + 1'b1;
                        estado <= S_PEDIR;
                    end
                end

                S_ESPERA: if (timer == T_LECTURA) begin
                    timer  <= 24'd0;
                    idx    <= 4'd0;
                    estado <= S_PEDIR;
                end else timer <= timer + 1'b1;

                default: estado <= S_ARRANQUE;
            endcase
        end
    end
endmodule
