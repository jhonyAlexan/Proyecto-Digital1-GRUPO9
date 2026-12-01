`timescale 1ns / 1ps

module tb_imu_mando;
    reg  clk   = 0;
    reg  rst_n = 0;
    wire sclk, mosi, cs_n, golpe;
    reg  miso  = 0;

    // Usamos CLK_FREQ = 100_000 (100 kHz) en simulación para que los tiempos de espera
    // sean cortos y el testbench corra en pocos milisegundos simulados
    imu_mando #(
        .CLK_FREQ(100_000)
    ) dut (
        .clk(clk),
        .rst_n(rst_n),
        .sclk(sclk),
        .mosi(mosi),
        .miso(miso),
        .cs_n(cs_n),
        .golpe(golpe)
    );

    always #18.5 clk = ~clk;

    // Simulador de respuesta MISO del BMI160 (inyecta valores altos en los bytes de datos)
    reg [7:0] byte_sim = 8'h7F; // 0x7F7F = +32639 en complemento a dos (golpe fuerte)
    integer bit_i;

    always @(negedge cs_n) begin
        // Ignorar primeros 8 pulsos (dirección enviada por MOSI)
        repeat(8) @(negedge sclk);
        // Responder en los siguientes 8 pulsos por MISO
        for (bit_i = 7; bit_i >= 0; bit_i = bit_i - 1) begin
            miso = byte_sim[bit_i];
            @(negedge sclk);
        end
        miso = 1'b0;
    end

    initial begin
        $dumpfile("ondas_imu_mando.vcd");
        $dumpvars(0, tb_imu_mando);

        #100 rst_n = 1;

        // Esperar hasta que golpe suba a 1 o timeout de seguridad
        fork
            begin
                wait(golpe == 1'b1);
                $display("[OK] PASS: Golpe detectado correctamente (golpe = 1) en t = %0t ns", $time);
            end
            begin
                #15_000_000;
                $display("[ERROR] FAIL: Timeout esperando deteccion de golpe");
            end
        join_any
        disable fork;

        #5000;
        $finish;
    end
endmodule

