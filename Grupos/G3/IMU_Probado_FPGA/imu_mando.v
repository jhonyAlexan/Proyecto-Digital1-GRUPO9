//Modulo preliminar adaptado a las peticiones o issue del G5
module imu_mando #(
    parameter integer CLK_FREQ = 27_000_000
)(
    input  wire clk,
    input  wire rst_n,   // Reset activo en bajo (0 = reinicia, 1 = opera)
    output wire sclk,
    output wire mosi,
    input  wire miso,
    output wire cs_n,
    output wire golpe    // Salida de 1 bit hacia el empaquetador (punch)
);

    // Tiempos escalados automáticamente según CLK_FREQ
    localparam integer T_50MS  = (CLK_FREQ / 1000) * 50;
    localparam integer T_10MS  = (CLK_FREQ / 1000) * 10;
    localparam integer T_90MS  = (CLK_FREQ / 1000) * 90;
    localparam integer T_150MS = (CLK_FREQ / 1000) * 150;
    localparam integer T_100MS = (CLK_FREQ / 1000) * 100;

    // Estados de la FSM principal de inicialización y lectura
    localparam [3:0] E_BOOT      = 4'd0,
                     E_DUMMY     = 4'd1,
                     E_ACC_ON    = 4'd2,
                     E_ACC_WAIT  = 4'd3,
                     E_GYR_ON    = 4'd4,
                     E_GYR_WAIT  = 4'd5,
                     E_READ_REQ  = 4'd6,
                     E_READ_WAIT = 4'd7,
                     E_LOOP_WAIT = 4'd8;

    reg [3:0]  estado = E_BOOT;
    reg [23:0] cnt_espera = 24'd0;
    reg [3:0]  reg_idx = 4'd0;

    // Señales hacia el controlador SPI
    reg         spi_start = 1'b0;
    reg  [15:0] spi_tx = 16'd0;
    wire [7:0]  spi_rx;
    wire        spi_done;

    // Buffer de desplazamiento para los 12 bytes (6 ejes de 16 bits)
    reg [95:0] imu_shift = 96'd0;
    reg        sample_valid = 1'b0;

    spi_master u_spi (
        .clk(clk),
        .rst_n(rst_n),
        .start(spi_start),
        .tx_data(spi_tx),
        .rx_data(spi_rx),
        .done(spi_done),
        .sclk(sclk),
        .mosi(mosi),
        .miso(miso),
        .cs_n(cs_n)
    );

    // FSM de lectura continua de registros 0x0C a 0x17 del BMI160
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            estado       <= E_BOOT;
            cnt_espera   <= 24'd0;
            reg_idx      <= 4'd0;
            spi_start    <= 1'b0;
            spi_tx       <= 16'd0;
            imu_shift    <= 96'd0;
            sample_valid <= 1'b0;
        end else begin
            spi_start    <= 1'b0;
            sample_valid <= 1'b0;

            case (estado)
                E_BOOT: begin
                    if (cnt_espera >= T_50MS) begin
                        cnt_espera <= 24'd0;
                        spi_tx     <= 16'hFF00; // Lectura dummy a 0x7F para activar SPI
                        spi_start  <= 1'b1;
                        estado     <= E_DUMMY;
                    end else begin
                        cnt_espera <= cnt_espera + 1'b1;
                    end
                end

                E_DUMMY: begin
                    if (spi_done) begin
                        spi_tx    <= 16'h7E11; // CMD: Acelerómetro en modo normal
                        spi_start <= 1'b1;
                        estado    <= E_ACC_ON;
                    end
                end

                E_ACC_ON: begin
                    if (spi_done) begin
                        cnt_espera <= 24'd0;
                        estado     <= E_ACC_WAIT;
                    end
                end

                E_ACC_WAIT: begin
                    if (cnt_espera >= T_10MS) begin
                        cnt_espera <= 24'd0;
                        spi_tx     <= 16'h7E15; // CMD: Giroscopio en modo normal
                        spi_start  <= 1'b1;
                        estado     <= E_GYR_ON;
                    end else begin
                        cnt_espera <= cnt_espera + 1'b1;
                    end
                end

                E_GYR_ON: begin
                    if (spi_done) begin
                        cnt_espera <= 24'd0;
                        estado     <= E_GYR_WAIT;
                    end
                end

                E_GYR_WAIT: begin
                    if (cnt_espera >= T_90MS) begin
                        cnt_espera <= 24'd0;
                        reg_idx    <= 4'd0;
                        estado     <= E_READ_REQ;
                    end else begin
                        cnt_espera <= cnt_espera + 1'b1;
                    end
                end

                E_READ_REQ: begin
                    spi_tx    <= {1'b1, (7'h0C + {3'd0, reg_idx}), 8'h00};
                    spi_start <= 1'b1;
                    estado    <= E_READ_WAIT;
                end

                E_READ_WAIT: begin
                    if (spi_done) begin
                        imu_shift <= {spi_rx, imu_shift[95:8]}; // Little-endian LSB primero
                        if (reg_idx == 4'd11) begin
                            sample_valid <= 1'b1;
                            cnt_espera   <= 24'd0;
                            estado       <= E_LOOP_WAIT;
                        end else begin
                            reg_idx <= reg_idx + 1'b1;
                            estado  <= E_READ_REQ;
                        end
                    end
                end

                E_LOOP_WAIT: begin
                    if (cnt_espera >= T_10MS) begin
                        cnt_espera <= 24'd0;
                        reg_idx    <= 4'd0;
                        estado     <= E_READ_REQ;
                    end else begin
                        cnt_espera <= cnt_espera + 1'b1;
                    end
                end

                default: estado <= E_BOOT;
            endcase
        end
    end

    // Extracción de los 6 ejes de 16 bits con signo
    wire signed [15:0] gx = imu_shift[15:0];
    wire signed [15:0] gy = imu_shift[31:16];
    wire signed [15:0] gz = imu_shift[47:32];
    wire signed [15:0] ax = imu_shift[63:48];
    wire signed [15:0] ay = imu_shift[79:64];
    wire signed [15:0] az = imu_shift[95:80];

    detector_golpe #(
        .UMBRAL_GOLPE(19'd45000),
        .PULSO_ALTO_CLK(T_150MS),
        .COOLDOWN_CLK(T_100MS)
    ) u_detector (
        .clk(clk),
        .rst_n(rst_n),
        .sample_valid(sample_valid),
        .gx(gx), .gy(gy), .gz(gz),
        .ax(ax), .ay(ay), .az(az),
        .golpe_out(golpe),
        .energia_out()
    );

endmodule

