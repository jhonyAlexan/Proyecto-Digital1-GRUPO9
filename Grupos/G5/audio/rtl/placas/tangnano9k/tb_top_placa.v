// tb_top_placa: comprueba el módulo superior de la Tang Nano 9K antes de cargarlo.
// Reset, escrituras en el bus, períodos de BCLK y LRCLK, arranque, botón S2 con rebote, LEDs y S1.
`timescale 1ps/1ps
module tb_top_placa;
    localparam integer T_CLK = 37036;          // 27 MHz
    reg  clk = 0, btn_s1 = 1, btn_s2 = 1;
    wire audio_bclk, audio_lrclk, audio_din;
    wire [5:0] led;
    integer bien = 0, fallan = 0, i;

    always #(T_CLK / 2) clk = ~clk;

    // Rebote corto para que la simulación no tarde: 100 ciclos en vez de 10 ms
    top_audio_tangnano9k #(.CICLOS_REBOTE(100)) dut (
        .clk(clk), .btn_s1(btn_s1), .btn_s2(btn_s2),
        .audio_bclk(audio_bclk), .audio_lrclk(audio_lrclk), .audio_din(audio_din), .led(led)
    );

    task comprobar(input ok, input [8*48-1:0] texto);
        begin
            if (ok) bien = bien + 1;
            else begin fallan = fallan + 1; $display("   FALLA: %0s", texto); end
        end
    endtask

    // Presiona S2 con rebote: cambia varias veces al bajar y al subir, como un botón real
    task presionar_s2;
        begin
            for (i = 0; i < 6; i = i + 1) begin btn_s2 = ~btn_s2; repeat (7) @(posedge clk); end
            btn_s2 = 0; repeat (400) @(posedge clk);
            for (i = 0; i < 6; i = i + 1) begin btn_s2 = ~btn_s2; repeat (7) @(posedge clk); end
            btn_s2 = 1; repeat (400) @(posedge clk);
        end
    endtask

    integer t0, t1;   // instantes de dos flancos seguidos, para medir períodos

    // Arranque (condición de la hoja de datos del MAX98357A): después del reset, el primer
    // cambio de LRCLK debe llegar a menos de medio período de LRCLK (16 BCLK = 288 ciclos)
    // de la primera subida de BCLK.
    integer t_bclk = 0, t_lrclk = 0;
    initial begin
        @(negedge dut.rst);
        @(posedge audio_bclk); t_bclk  = $time;
        @(audio_lrclk);        t_lrclk = $time;
    end
    initial begin
        $dumpfile("tb_top_placa.vcd");
        $dumpvars(0, tb_top_placa);

        // 1. Al encender: reset interno y tres escrituras
        repeat (40) @(posedge clk);
        comprobar(dut.u_audio.freq == 16'd615, "FREQ = 615 (La4) despues del reset");
        comprobar(dut.u_audio.vol == 7'd32,    "VOL = 32 despues del reset");
        comprobar(dut.u_audio.enable == 1'b1,  "ENABLE = 1 despues del reset");
        comprobar(led[2:0] == ~3'd5,           "LEDs 0 a 2 muestran la nota 5");

        // 2. Períodos de BCLK (18 ciclos) y LRCLK (576 ciclos)
        @(posedge audio_bclk); t0 = $time; @(posedge audio_bclk); t1 = $time;
        comprobar((t1 - t0) / T_CLK == 18, "BCLK dura 18 ciclos");
        @(posedge audio_lrclk); t0 = $time; @(posedge audio_lrclk); t1 = $time;
        comprobar((t1 - t0) / T_CLK == 576, "LRCLK dura 576 ciclos");
        $display("   arranque: LRCLK cambia %0d ciclos despues de la primera subida de BCLK", (t_lrclk - t_bclk) / T_CLK);
        comprobar((t_lrclk - t_bclk) / T_CLK < 288, "arranque: LRCLK a menos de 288 ciclos de BCLK");

        // 3. S2 con rebote: una sola nota por cada vez que se presiona
        presionar_s2;
        comprobar(dut.u_audio.freq == 16'd690, "S2 una vez: Si4, FREQ = 690");
        comprobar(led[2:0] == ~3'd6,           "LEDs muestran la nota 6");
        presionar_s2; presionar_s2;
        comprobar(dut.u_audio.freq == 16'd366, "S2 tres veces: vuelve a Do4, FREQ = 366");

        // 4. S1 devuelve todo a La4
        btn_s1 = 0; repeat (20) @(posedge clk); btn_s1 = 1; repeat (40) @(posedge clk);
        comprobar(dut.u_audio.freq == 16'd615, "S1: vuelve a La4, FREQ = 615");

        $display("== tb_top_placa: %0d comprobaciones bien, %0d fallan == %0s",
                 bien, fallan, (fallan == 0) ? "PASA" : "NO PASA");
        $finish;
    end
endmodule
