`timescale 1ns / 1ps
// tb_mando: prueba del mando completo, con un modelo de la ESP32-C3 y uno del BMI160.
//
// Modelo de la ESP32-C3 (hace lo mismo que mando_c3.ino):
//   - Lee los bytes que salen de la FPGA. Fuera de una trama, '?' es una solicitud y
//     0xAA abre una trama de 8 bytes. Responde cada '?' con el paquete del joystick.
//   - Revisa cada trama: jugador, secuencia, X, Y, botón, golpe y XOR.
// Modelo del BMI160: esclavo SPI en modo 0 con los registros 0x0C a 0x17.
//
// Para que la simulación sea corta, la solicitud sale cada 2 ms (no 10), la trama 1 ms
// después (no 5) y los tiempos de la IMU se acortan. La lógica es la misma.
//
// Guion:
//   0 ms   X = +70, Y = -10, botón suelto
//   7 ms   X = -127, Y = +127, botón presionado
//   11 ms  golpe en la IMU durante 1 ms
//   15 ms  golpe de prueba (botón S2) durante 3 ms
//   19 ms  la ESP32-C3 deja de responder: las tramas deben seguir con los últimos valores
//   43 ms  vuelve a responder con X = +10, Y = -20, botón suelto
//   50 ms  botón B de la PCB (boton_prueba) durante 3 ms: debe salir en las tramas
//   55 ms  fin
module tb_mando #(
    // Opciones de la sección 8.5; el Makefile las cambia con make INVERTIR=1 o make CLICK=0
    parameter [0:0] INVERTIR_EJES = 1'b0,
    parameter [0:0] USAR_CLICK    = 1'b1
);
    localparam integer CLK_HZ  = 27_000_000;
    localparam real    T_CLK   = 1.0e9 / CLK_HZ;      // 37,04 ns
    localparam integer PERIODO = 54_000;              // '?' cada 2 ms
    localparam integer RETARDO = 27_000;              // trama 1 ms después del '?'
    localparam [3:0]   JUGADOR = 4'd2;                // se prueba con el jugador 2
    localparam real    BIT_NS  = 1.0e9 / 115_200;     // bit de la ESP32-C3: 8680,6 ns
    localparam real    MS      = 1.0e6;

    // ------------------------------------------------------------------ DUT
    reg  clk = 1'b0;
    always #(T_CLK / 2) clk = ~clk;

    reg  rst = 1'b1;
    wire uart_tx;                 // FPGA -> ESP32-C3
    reg  esp_tx = 1'b1;           // ESP32-C3 -> FPGA
    wire sclk, mosi, cs_n;
    reg  miso_m = 1'b1;
    reg  golpe_prueba = 1'b0;
    reg  boton_prueba = 1'b0;
    wire [7:0] eje_x, eje_y;
    wire boton, golpe, comunicacion_ok, trama;

    mando #(.CLK_HZ(CLK_HZ), .JUGADOR(JUGADOR),
            .INVERTIR_EJES(INVERTIR_EJES), .USAR_CLICK(USAR_CLICK),
            .PERIODO_SOLICITUD(PERIODO), .RETARDO_TRAMA(RETARDO),
            .IMU_ARRANQUE(2700), .IMU_T_ACC(2700), .IMU_T_GYR(2700), .IMU_T_LECTURA(5400),
            .PULSO_GOLPE(24'd54_000), .ESPERA_GOLPE(24'd27_000)) dut (
        .clk(clk), .rst(rst),
        .uart_rx(esp_tx), .uart_tx(uart_tx),
        .sclk(sclk), .mosi(mosi), .miso(miso_m), .cs_n(cs_n),
        .golpe_prueba(golpe_prueba), .boton_prueba(boton_prueba),
        .eje_x(eje_x), .eje_y(eje_y), .boton(boton), .golpe(golpe),
        .comunicacion_ok(comunicacion_ok), .trama(trama)
    );

    // ---------------------------------------------------------- resultados
    integer bien = 0, mal = 0;
    task revisa(input cond, input [8*72-1:0] texto);
        begin
            if (cond) bien = bien + 1;
            else begin
                mal = mal + 1;
                $display("FALLA en %0.3f ms: %0s", $realtime / MS, texto);
            end
        end
    endtask

    // ------------------------------------------------------ modelo del BMI160
    reg signed [15:0] m_gx = 16'sd100, m_gy = 16'sd100, m_gz = 16'sd100;
    reg signed [15:0] m_ax = 16'sd0,   m_ay = 16'sd0,   m_az = 16'sd16384;   // 1 g en Z
    integer sp_r = 0, sp_f = 0;
    reg [7:0] sp_dir = 8'd0, sp_dato_in = 8'd0, sp_dato_out = 8'd0;
    integer cmd_escritos = 0, lecturas = 0;
    reg [7:0] cmd1 = 8'd0, cmd2 = 8'd0;

    function [7:0] registro(input [6:0] a);
        case (a)
            7'h0C: registro = m_gx[7:0];   7'h0D: registro = m_gx[15:8];
            7'h0E: registro = m_gy[7:0];   7'h0F: registro = m_gy[15:8];
            7'h10: registro = m_gz[7:0];   7'h11: registro = m_gz[15:8];
            7'h12: registro = m_ax[7:0];   7'h13: registro = m_ax[15:8];
            7'h14: registro = m_ay[7:0];   7'h15: registro = m_ay[15:8];
            7'h16: registro = m_az[7:0];   7'h17: registro = m_az[15:8];
            7'h00: registro = 8'hD1;       // CHIP_ID
            default: registro = 8'h00;
        endcase
    endfunction

    always @(negedge cs_n) begin
        sp_r = 0; sp_f = 0; sp_dir = 8'd0; sp_dato_in = 8'd0;
    end
    always @(posedge sclk) if (!cs_n) begin          // el BMI160 lee MOSI en la subida
        if (sp_r < 8) sp_dir = {sp_dir[6:0], mosi};
        else          sp_dato_in = {sp_dato_in[6:0], mosi};
        sp_r = sp_r + 1;
        if (sp_r == 8 && sp_dir[7]) sp_dato_out = registro(sp_dir[6:0]);
    end
    always @(negedge sclk) if (!cs_n) begin          // y cambia MISO en la bajada
        sp_f = sp_f + 1;
        if (sp_f >= 8 && sp_f <= 15) miso_m = sp_dato_out[15 - sp_f];
    end
    always @(posedge cs_n) begin
        if (sp_r == 16) begin
            if (!sp_dir[7] && sp_dir[6:0] == 7'h7E) begin
                cmd_escritos = cmd_escritos + 1;
                if (cmd_escritos == 1) cmd1 = sp_dato_in;
                if (cmd_escritos == 2) cmd2 = sp_dato_in;
            end
            if (sp_dir[7] && sp_dir[6:0] >= 7'h0C && sp_dir[6:0] <= 7'h17)
                lecturas = lecturas + 1;
        end
        miso_m = 1'b1;
    end

    // --------------------------------------------------- modelo de la ESP32-C3
    reg  signed [7:0] x_esp = 8'sd70, y_esp = -8'sd10;
    reg               boton_esp = 1'b0, responder = 1'b1;
    reg        [7:0]  seq_esp = 8'd0;
    // Lo que la FPGA debe tener guardado: la última respuesta que terminó de llegar
    reg  signed [7:0] x_resp = 8'sd0, y_resp = 8'sd0;
    reg               boton_resp = 1'b0;

    integer solicitudes = 0, respuestas = 0, tramas = 0, bytes_raros = 0;
    integer punch_imu = 0, punch_s2 = 0, punch_antes = 0, tramas_sin_esp = 0;
    integer tramas_x70 = 0, tramas_x127 = 0, tramas_x10 = 0, tramas_b = 0;
    real    t_byte = 0.0, t_sol = -1.0, t_trama = 0.0;
    reg [7:0] tr [0:7];
    integer n = 0;
    reg [7:0] seq_ant = 8'd0;
    reg       punch_disparo = 1'b0;
    reg       b_disparo     = 1'b0;
    event     ev_responder;

    // El empaquetador copia el golpe en el mismo flanco en que ve el disparo
    always @(posedge clk) if (trama) punch_disparo <= golpe;
    // Y el botón B de la PCB, que se suma al del joystick
    always @(posedge clk) if (trama) b_disparo <= boton_prueba;

    task enviar_esp(input [7:0] b);
        integer i;
        begin
            esp_tx = 1'b0; #(BIT_NS);
            for (i = 0; i < 8; i = i + 1) begin esp_tx = b[i]; #(BIT_NS); end
            esp_tx = 1'b1; #(BIT_NS);
        end
    endtask

    // Respuesta a '?': AA, jugador, secuencia, X, Y, botón, ataque = 0, XOR
    reg [7:0] p [0:7];
    integer j;
    always @(ev_responder) begin
        #(20_000);                                   // la C3 tarda unos 20 us en responder
        p[0] = 8'hAA; p[1] = {4'd0, JUGADOR}; p[2] = seq_esp;
        p[3] = x_esp; p[4] = y_esp; p[5] = {7'd0, boton_esp}; p[6] = 8'd0;
        p[7] = p[1] ^ p[2] ^ p[3] ^ p[4] ^ p[5] ^ p[6];
        for (j = 0; j < 8; j = j + 1) enviar_esp(p[j]);
        seq_esp    = seq_esp + 1;
        respuestas = respuestas + 1;
        #(2_000);                                    // la FPGA valida y guarda
        x_resp = fx(p[3]); y_resp = fx(p[4]); boton_resp = p[5][0] & USAR_CLICK;
    end

    // Lo que debe llevar la trama para un eje que mandó la ESP32: igual, o su negativo con INVERTIR_EJES
    function [7:0] fx(input [7:0] v);
        fx = INVERTIR_EJES ? 8'd0 - v : v;
    endfunction

    task revisar_trama;
        reg [7:0] chk;
        real dt;
        begin
            chk = tr[1] ^ tr[2] ^ tr[3] ^ tr[4] ^ tr[5] ^ tr[6];
            revisa(chk == tr[7],                          "XOR de la trama");
            revisa(tr[1] == {4'd0, JUGADOR},              "jugador de la trama");
            if (tramas > 0) revisa(tr[2] == seq_ant + 8'd1, "secuencia consecutiva");
            seq_ant = tr[2];
            revisa(tr[3] == x_resp,                       "X de la trama = último X recibido");
            revisa(tr[4] == y_resp,                       "Y de la trama = último Y recibido");
            revisa(tr[5] == {7'd0, boton_resp | b_disparo}, "botón de la trama (joystick o B)");
            revisa(tr[6] == {7'd0, punch_disparo},        "golpe de la trama");
            dt = t_trama - t_sol;                         // retardo desde el inicio del '?'
            revisa(dt >= RETARDO * T_CLK && dt <= RETARDO * T_CLK + 1000.0,
                   "la trama sale 1 ms después del '?'");
            tramas = tramas + 1;
            if (tr[6][0] && t_trama < 11.0 * MS)                       punch_antes = punch_antes + 1;
            if (tr[6][0] && t_trama > 11.0 * MS && t_trama < 14.5 * MS) punch_imu = punch_imu + 1;
            if (tr[6][0] && t_trama > 15.0 * MS && t_trama < 18.5 * MS) punch_s2 = punch_s2 + 1;
            if (t_trama > 20.0 * MS && t_trama < 43.0 * MS)            tramas_sin_esp = tramas_sin_esp + 1;
            if (tr[3] == fx(8'd70))                                     tramas_x70 = tramas_x70 + 1;
            if (tr[3] == fx(8'h81) && tr[4] == fx(8'd127) && tr[5] == {7'd0, USAR_CLICK})
                                                                        tramas_x127 = tramas_x127 + 1;
            if (tr[3] == fx(8'd10) && tr[4] == fx(8'hEC) && tr[5] == 8'd0) tramas_x10 = tramas_x10 + 1;
            if (tr[5][0] && t_trama > 50.0 * MS && t_trama < 53.5 * MS) tramas_b = tramas_b + 1;
        end
    endtask

    task procesar(input [7:0] b);
        begin
            if (n == 0) begin
                if (b == 8'h3F) begin
                    if (t_sol > 0.0)
                        revisa(t_byte - t_sol > PERIODO * T_CLK - 100.0 &&
                               t_byte - t_sol < PERIODO * T_CLK + 100.0, "un '?' cada 2 ms");
                    t_sol = t_byte;
                    solicitudes = solicitudes + 1;
                    if (responder) -> ev_responder;
                end else if (b == 8'hAA) begin
                    tr[0] = b; n = 1; t_trama = t_byte;
                end else begin
                    bytes_raros = bytes_raros + 1;
                end
            end else begin
                tr[n] = b; n = n + 1;
                if (n == 8) begin n = 0; revisar_trama; end
            end
        end
    endtask

    // Receptor del cable FPGA -> ESP32-C3: muestrea cada bit en su centro
    reg [7:0] rx_b;
    integer k;
    always begin
        @(negedge uart_tx);
        t_byte = $realtime;
        #(BIT_NS / 2);
        if (uart_tx == 1'b0) begin
            for (k = 0; k < 8; k = k + 1) begin #(BIT_NS); rx_b[k] = uart_tx; end
            #(BIT_NS);
            revisa(uart_tx == 1'b1, "bit de parada en el cable hacia la C3");
            procesar(rx_b);
        end
    end

    // Nunca deben transmitir a la vez la solicitud y las tramas
    integer solapes = 0;
    always @(posedge clk) if (dut.tx_busy && dut.u_joystick.tx_ocupado) solapes = solapes + 1;

    // ---------------------------------------------------------------- guion
    initial begin
        $dumpfile("tb_mando.vcd");
        $dumpvars(1, tb_mando);
        $dumpvars(1, dut);

        #1000 rst = 1'b0;

        #(7.0 * MS - 1000);                                       // 7 ms
        x_esp = -8'sd127; y_esp = 8'sd127; boton_esp = 1'b1;
        revisa(comunicacion_ok == 1'b1, "comunicación con la C3 funcionando");

        #(4.0 * MS);                                              // 11 ms: golpe en la IMU
        m_gx = 16'sd25000; m_gy = 16'sd25000; m_gz = 16'sd25000;
        #(1.0 * MS);
        m_gx = 16'sd100;   m_gy = 16'sd100;   m_gz = 16'sd100;

        #(3.0 * MS);                                              // 15 ms: golpe con S2
        golpe_prueba = 1'b1;
        #(3.0 * MS);
        golpe_prueba = 1'b0;

        #(1.0 * MS);                                              // 19 ms: la C3 se calla
        responder = 1'b0;
        #(24.0 * MS);                                             // 43 ms
        revisa(comunicacion_ok == 1'b0, "sin respuestas, comunicacion_ok cae a 0");
        x_esp = 8'sd10; y_esp = -8'sd20; boton_esp = 1'b0;
        responder = 1'b1;
        #(7.0 * MS);                                              // 50 ms
        revisa(comunicacion_ok == 1'b1, "la comunicación vuelve");
        boton_prueba = 1'b1;                                      // 50 ms: botón B de la PCB
        #(3.0 * MS);
        boton_prueba = 1'b0;
        #(2.0 * MS);                                              // 55 ms

        // IMU
        revisa(cmd1 == 8'h11, "IMU: acelerómetro en modo normal (CMD = 0x11)");
        revisa(cmd2 == 8'h15, "IMU: giroscopio en modo normal (CMD = 0x15)");
        revisa(lecturas >= 12 * 50, "IMU: más de 50 lecturas de los 12 registros");
        // Golpes
        revisa(punch_antes == 0, "ningún golpe antes de los 11 ms");
        revisa(punch_imu > 0,    "el golpe de la IMU llega en las tramas");
        revisa(punch_s2 > 0,     "el golpe de prueba (S2) llega en las tramas");
        // Los valores del joystick llegan de verdad a las tramas
        revisa(tramas_x70 > 0,  "tramas con X = +70");
        revisa(tramas_x127 > 0, "tramas con X = -127, Y = +127 y botón");
        revisa(tramas_x10 > 0,  "tramas con X = +10 e Y = -20 después de volver");
        revisa(tramas_b > 0,    "el botón B de la PCB llega en las tramas");
        revisa(eje_x == fx(8'd10) && eje_y == fx(8'hEC), "la FPGA guardó los últimos valores");
        // Tramas y líneas
        revisa(tramas_sin_esp >= 10, "las tramas siguen aunque la C3 no responda");
        revisa(solapes == 0,     "la solicitud y la trama nunca salen a la vez");
        revisa(bytes_raros == 0, "fuera de las tramas solo sale '?'");

        $display("IMU: %0d lecturas de registros. Golpes en tramas: %0d por la IMU, %0d por S2.",
                 lecturas, punch_imu, punch_s2);
        $display("Tramas: %0d con X = +70, %0d con X = -127, %0d con X = +10, %0d con el botón B; %0d sin respuesta de la C3.",
                 tramas_x70, tramas_x127, tramas_x10, tramas_b, tramas_sin_esp);
        $display("Opciones: INVERTIR_EJES = %0d, USAR_CLICK = %0d.", INVERTIR_EJES, USAR_CLICK);
        $display("%0d solicitudes, %0d respuestas, %0d tramas, %0d comprobaciones bien, %0d fallan == %0s",
                 solicitudes, respuestas, tramas, bien, mal, (mal == 0) ? "PASA" : "NO PASA");
        $finish;
    end
endmodule
