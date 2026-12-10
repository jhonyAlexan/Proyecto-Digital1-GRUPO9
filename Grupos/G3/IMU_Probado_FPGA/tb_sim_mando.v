`timescale 1ns / 1ps

module tb_sim_mando;
    reg               clk = 0;
    reg               rst_n = 0;
    reg               sample_valid = 0;
    reg signed [15:0] gx = 0, gy = 0, gz = 0;
    reg signed [15:0] ax = 0, ay = 0, az = 0;
    wire              golpe_out;
    wire [18:0]       energia_out;

    localparam [18:0] UMBRAL_TEST  = 19'd65000;
    localparam [23:0] PULSO_TEST   = 24'd12;
    localparam [23:0] COOLDOWN_TEST = 24'd8;

    // Modelo conductual del muestreo de golpe_out en la trama del mando
    // (Nota: no conecta el modulo real del mando/periferico MMIO; documentar
    // por separado la integracion definitiva y el valor real de PULSO_ALTO_CLK).
    reg [7:0] trama_mando = 8'h00;

    detector_golpe #(
        .UMBRAL_GOLPE(UMBRAL_TEST),
        .PULSO_ALTO_CLK(PULSO_TEST),
        .COOLDOWN_CLK(COOLDOWN_TEST)
    ) dut (
        .clk(clk), .rst_n(rst_n),
        .sample_valid(sample_valid),
        .gx(gx), .gy(gy), .gz(gz),
        .ax(ax), .ay(ay), .az(az),
        .golpe_out(golpe_out),
        .energia_out(energia_out)
    );

    always #18.5 clk = ~clk;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) trama_mando <= 8'h00;
        else        trama_mando <= {7'b0000000, golpe_out};
    end

    // Temporizador de seguridad anti-cuelgue
    initial begin
        #2_000_000;
        $display("FAIL [TIMEOUT]: la simulacion excedio el tiempo limite");
        $fatal(1, "Timeout en tb_sim_mando");
    end

    task enviar_muestra;
        input signed [15:0] t_gx, t_gy, t_gz;
        input signed [15:0] t_ax, t_ay, t_az;
        begin
            @(posedge clk);
            gx <= t_gx; gy <= t_gy; gz <= t_gz;
            ax <= t_ax; ay <= t_ay; az <= t_az;
            sample_valid <= 1'b1;
            @(posedge clk);
            sample_valid <= 1'b0;
        end
    endtask

    initial begin
        $dumpfile("ondas_sim_mando.vcd");
        $dumpvars(0, tb_sim_mando);

        #100 rst_n = 1;

        // 1. Sin golpe: energia = 500 + 16384 = 16884 (< 65000) -> bit = 0
        enviar_muestra(16'sd0, 16'sd0, 16'sd0, 16'sd500, 16'sd0, 16'sd16384);
        @(posedge clk); #1;
        if (golpe_out !== 1'b0 || trama_mando[0] !== 1'b0) begin
            $display("FAIL [1]: activo sin golpe (energia=%0d, golpe_out=%b, trama[0]=%b)",
                     energia_out, golpe_out, trama_mando[0]);
            $fatal(1, "Fallo caso 1: sin golpe");
        end

        // 2. Primer impacto: |32000|+|-30000|+|10000| + |-12000 - 500| = 84500 (> 65000)
        enviar_muestra(16'sd32000, -16'sd30000, 16'sd10000, -16'sd12000, 16'sd0, 16'sd16384);
        repeat (3) @(posedge clk); #1;
        if (golpe_out !== 1'b1 || trama_mando[0] !== 1'b1) begin
            $display("FAIL [2]: no se activo golpe en impacto (energia=%0d, golpe_out=%b, trama[0]=%b)",
                     energia_out, golpe_out, trama_mando[0]);
            $fatal(1, "Fallo caso 2: activacion por impacto");
        end

        // Esperar fin de ST_PULSO (PULSO_TEST + 1 ciclos desde timer=0) y entrar en ST_COOLDOWN
        repeat (PULSO_TEST + 2) @(posedge clk); #1;
        if (golpe_out !== 1'b0 || trama_mando[0] !== 1'b0) begin
            $display("FAIL [2b]: golpe_out no bajo al terminar el pulso (golpe_out=%b)", golpe_out);
            $fatal(1, "Fallo caso 2b: fin de pulso");
        end

        // 3. Antirrebote: segundo impacto fuerte DURANTE cooldown -> debe ignorarse
        // Se envia en el primer ciclo de cooldown; queda tiempo de cooldown restante
        enviar_muestra(16'sd32000, -16'sd32000, 16'sd16000, 16'sd16000, -16'sd16000, 16'sd16000);
        @(posedge clk); #1;
        if (golpe_out !== 1'b0 || trama_mando[0] !== 1'b0) begin
            $display("FAIL [3]: re-disparo indebido durante cooldown (golpe_out=%b, trama[0]=%b)",
                     golpe_out, trama_mando[0]);
            $fatal(1, "Fallo caso 3: antirrebote durante cooldown");
        end

        // Completar el cooldown restante para regresar a ST_LISTO
        repeat (COOLDOWN_TEST) @(posedge clk); #1;

        // 4. Nuevo impacto TRAS cooldown -> debe volver a disparar golpe_out=1
        // Nota: prev_a* quedo en (16000, -16000, 16000), asi que al volver a (0, 0, 16384)
        // |dax| + |day| + |daz| = 16000 + 16000 + 384 = 32384; sumando giroscopio > 65000
        enviar_muestra(16'sd30000, -16'sd25000, 16'sd10000, 16'sd0, 16'sd0, 16'sd16384);
        repeat (2) @(posedge clk); #1;
        if (golpe_out !== 1'b1 || trama_mando[0] !== 1'b1) begin
            $display("FAIL [4]: no redisparo tras cooldown (energia=%0d, golpe_out=%b, trama[0]=%b)",
                     energia_out, golpe_out, trama_mando[0]);
            $fatal(1, "Fallo caso 4: redisparo tras cooldown");
        end

        // Esperar a que termine este segundo pulso antes de finalizar
        repeat (PULSO_TEST + 2) @(posedge clk);

        $display("PASS: sim_mando verificada (umbral, pulso, antirrebote en cooldown y redisparo)");
        $finish;
    end
endmodule
