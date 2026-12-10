`timescale 1ns / 1ps

module tb_spi_master_tabla;
    reg         clk = 0;
    reg         rst_n = 0;
    reg         start = 0;
    reg  [15:0] tx_data = 16'h0000;
    wire [7:0]  rx_data;
    wire        done;
    wire        sclk, mosi, cs_n;
    reg         miso = 0;

    spi_master dut (
        .clk(clk), .rst_n(rst_n),
        .start(start), .tx_data(tx_data),
        .rx_data(rx_data), .done(done),
        .sclk(sclk), .mosi(mosi), .miso(miso), .cs_n(cs_n)
    );

    // Reloj de 27 MHz (~37.037 ns de periodo -> semiciclo de 18.5 ns)
    always #18.5 clk = ~clk;

    localparam [15:0] TRAMA_PRUEBA = 16'h8000; // Lectura reg 0x00 (MSB=1)
    localparam [7:0]  BYTE_PRUEBA  = 8'hD1;   // 8'b1101_0001 esperado en rx_data

    integer i;
    integer errores = 0;
    integer ciclos_trama = 0;
    integer ciclos_done = 0;
    reg     capturando_trama = 0;
    reg [15:0] mosi_capturado = 16'h0000;
    integer mosi_idx = 15;

    // Temporizador de seguridad anti-cuelgue
    initial begin
        #2_000_000;
        $display("FAIL [TIMEOUT]: la simulacion excedio el tiempo limite");
        $fatal(1, "Timeout en tb_spi_master_tabla");
    end

    // Conteo de duracion de trama (T6) y ancho de pulso de 'done'
    always @(posedge clk) begin
        if (!rst_n) begin
            capturando_trama <= 1'b0;
            ciclos_trama     <= 0;
            ciclos_done      <= 0;
        end else begin
            if (capturando_trama && !done)
                ciclos_trama <= ciclos_trama + 1;

            if (done)
                ciclos_done <= ciclos_done + 1;
        end
    end

    // T5: captura de los 16 bits transmitidos por MOSI en cada flanco de subida de SCLK
    always @(posedge sclk) begin
        if (!cs_n && mosi_idx >= 0) begin
            mosi_capturado[mosi_idx] <= mosi;
            mosi_idx <= mosi_idx - 1;
        end
    end

    initial begin
        $dumpfile("ondas_spi_tabla.vcd");
        $dumpvars(0, tb_spi_master_tabla);

        // T0: Reset activo -> estado de reposo (cs_n=1, sclk=0, done=0, rx_data=0)
        #100;
        rst_n = 1;
        @(posedge clk); #1;
        if (cs_n !== 1'b1 || sclk !== 1'b0 || done !== 1'b0) begin
            $display("FAIL [T0]: reposo tras reset invalido cs_n=%b sclk=%b done=%b", cs_n, sclk, done);
            errores = errores + 1;
        end

        // T1: Sin 'start', el maestro permanece en reposo
        repeat (20) @(posedge clk); #1;
        if (cs_n !== 1'b1 || sclk !== 1'b0 || done !== 1'b0) begin
            $display("FAIL [T1]: sin start no debe iniciar trama cs_n=%b sclk=%b", cs_n, sclk);
            errores = errores + 1;
        end

        // T2: Arranque de trama al aceptar 'start' (cs_n baja a 0, mosi=1 en MSB de 16'h8000)
        @(posedge clk);
        tx_data <= TRAMA_PRUEBA;
        start   <= 1'b1;
        mosi_capturado <= 16'h0000;
        mosi_idx <= 15;
        @(posedge clk);
        start <= 1'b0;
        capturando_trama <= 1'b1;
        ciclos_trama <= 0; // Cuenta el ciclo actual de arranque
        #1;
        if (cs_n !== 1'b0 || mosi !== TRAMA_PRUEBA[15]) begin
            $display("FAIL [T2]: arranque invalido cs_n=%b mosi=%b (esperado mosi=%b)",
                     cs_n, mosi, TRAMA_PRUEBA[15]);
            errores = errores + 1;
        end

        // T4: Primera subida de SCLK ocurre 14 ciclos de clk tras aceptar 'start'
        @(posedge sclk);
        if (ciclos_trama !== 14) begin
            $display("FAIL [T4]: primer flanco de subida de sclk en ciclo %0d (esperado 14)", ciclos_trama);
            errores = errores + 1;
        end

        // T3 y T5: Primeros 8 bits (no almacenados en rx_data) + ultimos 8 bits por MISO (0xD1)
        // Se actualiza MISO en cada flanco de bajada de SCLK para muestreo estable en subida
        repeat (7) @(negedge sclk);
        for (i = 7; i >= 0; i = i - 1) begin
            @(negedge sclk);
            miso = BYTE_PRUEBA[i];
        end

        // T6: Fin de trama (done=1, cs_n=1, rx_data=0xD1, 448 ciclos, done de 1 ciclo)
        @(posedge done);
        capturando_trama <= 1'b0;
        #1;
        if (rx_data !== BYTE_PRUEBA || cs_n !== 1'b1) begin
            $display("FAIL [T6]: rx_data=0x%02h (esperado 0x%02h) cs_n=%b",
                     rx_data, BYTE_PRUEBA, cs_n);
            errores = errores + 1;
        end

        if (ciclos_trama !== 448) begin
            $display("FAIL [T6]: duracion de trama = %0d ciclos (esperado 448)", ciclos_trama);
            errores = errores + 1;
        end

        if (mosi_capturado !== TRAMA_PRUEBA) begin
            $display("FAIL [T5]: mosi_capturado=0x%04h (esperado 0x%04h)",
                     mosi_capturado, TRAMA_PRUEBA);
            errores = errores + 1;
        end

        // Verifica que 'done' dure exactamente 1 ciclo de reloj
        @(posedge clk); #1;
        if (ciclos_done !== 1 || done !== 1'b0) begin
            $display("FAIL [T6]: ancho de pulso done=%0d ciclos, done_actual=%b (esperado 1 ciclo)",
                     ciclos_done, done);
            errores = errores + 1;
        end

        if (errores == 0)
            $display("PASS: tb_spi_master_tabla (T0-T6 verificadas, rx_data=0x%02h)", rx_data);
        else begin
            $display("FAIL: %0d errores en tb_spi_master_tabla", errores);
            $fatal(1, "Fallo de verificacion en tb_spi_master_tabla");
        end

        #100 $finish;
    end
endmodule
