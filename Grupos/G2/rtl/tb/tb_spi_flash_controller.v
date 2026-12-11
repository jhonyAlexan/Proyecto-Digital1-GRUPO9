// ============================================================================
// Archivo: Grupos/G2/rtl/tb/tb_spi_flash_controller.v
// Descripcion: Banco de pruebas autoverificado DIRECTO sobre spi_flash_controller
//              (sin adaptador MMIO). Valida los criterios de aceptacion del
//              issue: tramas dinamicas len = 1, 2, 4, 5 bytes en SPI Modo 0,
//              retencion de done hasta un nuevo start, cs_hold y sincronizador
//              2-FF en spi_miso.
// Uso:   iverilog -g2005 -Wall -s tb_spi_flash_controller \
//            -o tb_ctrl.vvp spi_flash_controller.v tb/tb_spi_flash_controller.v
//        vvp tb_ctrl.vvp
// ============================================================================
`timescale 1ns / 1ps

module tb_spi_flash_controller;

    localparam real    CLK_HALF = 18.5185;   // 27 MHz
    localparam real    T_CLK    = 37.0370;
    localparam integer TICK_DIV = 4;         // f_SCLK = 27 MHz / 8 = 3.375 MHz

    reg         clk;
    reg         rst;
    reg         start;
    reg         cs_hold;
    reg  [7:0]  cmd;
    reg  [23:0] addr;
    reg  [7:0]  tx_data;
    wire [7:0]  rx_data;
    wire        busy;
    wire        done;
    wire        spi_cs_n;
    wire        spi_sclk;
    wire        spi_mosi;
    reg         spi_miso;

    integer passed;
    integer failed;

    spi_flash_controller #(.TICK_DIV(TICK_DIV)) dut (
        .clk(clk), .rst(rst), .start(start), .cs_hold(cs_hold),
        .cmd(cmd), .addr(addr), .tx_data(tx_data), .rx_data(rx_data),
        .busy(busy), .done(done),
        .spi_cs_n(spi_cs_n), .spi_sclk(spi_sclk), .spi_mosi(spi_mosi),
        .spi_miso(spi_miso)
    );

    initial clk = 1'b0;
    always #(CLK_HALF) clk = ~clk;

    // ------------------------------------------------------------------------
    // Verificador
    // ------------------------------------------------------------------------
    task check;
        input        ok;
        input [8*100-1:0] msg;
        begin
            if (ok) begin
                $display("[PASA]  %0s", msg);
                passed = passed + 1;
            end else begin
                $display("[FALLA] %0s", msg);
                failed = failed + 1;
            end
        end
    endtask

    // ------------------------------------------------------------------------
    // Modelo de Flash W25Q64JV (esclavo SPI Modo 0)
    //   - Muestrea MOSI en flanco de subida de SCLK
    //   - Cambia MISO en flanco de bajada de SCLK
    // ------------------------------------------------------------------------
    reg [7:0]  flash_mem [0:255];
    reg [7:0]  status_reg;

    integer    rise_cnt;          // flancos de subida desde CS=0
    reg [7:0]  s_shift;
    reg [7:0]  s_cmd;
    reg [23:0] s_addr;
    reg [7:0]  mosi_log [0:15];   // bytes completos que vio el esclavo
    integer    mosi_bytes;
    integer    frame_rises;       // flancos de subida de la trama actual (TB)

    always @(negedge spi_cs_n) begin
        rise_cnt = 0;
        s_shift  = 8'h00;
        s_cmd    = 8'h00;
        s_addr   = 24'h000000;
        spi_miso <= 1'b0;
    end

    always @(posedge spi_sclk) begin
        if (!spi_cs_n) begin
            s_shift  = {s_shift[6:0], spi_mosi};
            rise_cnt = rise_cnt + 1;
            frame_rises = frame_rises + 1;
            if ((rise_cnt % 8) == 0) begin
                mosi_log[mosi_bytes] = s_shift;
                mosi_bytes = mosi_bytes + 1;
                case (rise_cnt / 8)
                    1: s_cmd          = s_shift;
                    2: s_addr[23:16]  = s_shift;
                    3: s_addr[15:8]   = s_shift;
                    4: s_addr[7:0]    = s_shift;
                    default: ;
                endcase
            end
        end
    end

    integer k;
    always @(negedge spi_sclk) begin
        if (!spi_cs_n) begin
            if (s_cmd == 8'h03 && rise_cnt >= 32) begin
                k = rise_cnt - 32;
                spi_miso <= flash_mem[(s_addr[7:0] + (k / 8)) & 8'hFF][7 - (k % 8)];
            end else if (s_cmd == 8'h05 && rise_cnt >= 8) begin
                k = rise_cnt - 8;
                spi_miso <= status_reg[7 - (k % 8)];
            end else begin
                spi_miso <= 1'b0;
            end
        end
    end

    // ------------------------------------------------------------------------
    // Monitores de protocolo Modo 0 (muestreados con clk: sin carreras NBA)
    // ------------------------------------------------------------------------
    reg  prev_sclk, prev_mosi, prev_cs_n;
    integer viol_mosi_high;     // MOSI cambia con SCLK en alto o en el flanco de subida
    integer viol_sclk_idle;     // SCLK en alto con CS# en alto
    integer viol_cpol;          // SCLK en alto fuera de transaccion
    real    last_mosi_chg;
    real    setup_min;
    real    last_rise, period_meas;
    integer period_bad;

    initial begin
        prev_sclk = 0; prev_mosi = 0; prev_cs_n = 1;
        viol_mosi_high = 0; viol_sclk_idle = 0; viol_cpol = 0;
        last_mosi_chg = 0.0; setup_min = 1.0e9; last_rise = 0.0; period_bad = 0;
    end

    always @(posedge clk) begin
        if (!rst) begin
            // MOSI solo puede cambiar con SCLK en bajo (Modo 0)
            if (spi_sclk === 1'b1 && spi_mosi !== prev_mosi)
                viol_mosi_high = viol_mosi_high + 1;
            // SCLK jamas en alto con CS# en alto
            if (spi_sclk === 1'b1 && spi_cs_n === 1'b1)
                viol_sclk_idle = viol_sclk_idle + 1;
        end
        prev_sclk <= spi_sclk;
        prev_mosi <= spi_mosi;
        prev_cs_n <= spi_cs_n;
    end

    always @(spi_mosi) last_mosi_chg = $realtime;

    always @(posedge spi_sclk) begin
        // Tiempo de establecimiento de MOSI antes del flanco de subida
        if (($realtime - last_mosi_chg) < setup_min)
            setup_min = $realtime - last_mosi_chg;
        // Periodo de SCLK dentro de una misma trama
        if (last_rise != 0.0 && ($realtime - last_rise) < 400.0) begin
            period_meas = $realtime - last_rise;
            if (period_meas < (8.0*T_CLK - 0.05) || period_meas > (8.0*T_CLK + 0.05))
                period_bad = period_bad + 1;
        end
        last_rise = $realtime;
    end

    // ------------------------------------------------------------------------
    // Cobertura de estados de la FSM (5 estados)
    // ------------------------------------------------------------------------
    reg [4:0] st_seen;
    initial st_seen = 5'b00000;
    always @(posedge clk)
        case (dut.u_fsm_control.state)
            3'b000: st_seen[0] <= 1'b1;
            3'b001: st_seen[1] <= 1'b1;
            3'b010: st_seen[2] <= 1'b1;
            3'b011: st_seen[3] <= 1'b1;
            3'b100: st_seen[4] <= 1'b1;
            default: ;
        endcase

    // ------------------------------------------------------------------------
    // Tareas de estimulo
    // ------------------------------------------------------------------------
    task pulse_start;
        begin
            @(negedge clk);
            start = 1'b1;
            @(negedge clk);
            start = 1'b0;
        end
    endtask

    // Espera done=1 con guardia de tiempo
    task wait_done;
        integer g;
        begin
            g = 0;
            while (!(done === 1'b1 && busy === 1'b0) && g < 4000) begin
                @(posedge clk);
                g = g + 1;
            end
            @(posedge clk);
            #1;
            if (g >= 4000) check(1'b0, "Timeout esperando done=1");
        end
    endtask

    // Ejecuta una trama completa. Despues de start se cambian cmd/addr/tx_data a
    // basura para comprobar que se capturaron en T2 (LOAD_CMD).
    task run_frame;
        input [7:0]  c;
        input [23:0] a;
        input [7:0]  t;
        input        hold;
        begin
            mosi_bytes  = 0;
            frame_rises = 0;
            cmd = c; addr = a; tx_data = t; cs_hold = hold;
            pulse_start;
            cmd = 8'hEE; addr = 24'hDEAD00; tx_data = 8'hEE; // basura tras start
            wait_done;
        end
    endtask

    // ------------------------------------------------------------------------
    // Trazabilidad con la tabla ASMD (README G2, seccion 3.5, filas T0-T12).
    // Cada caso declara las filas que debe ejercitar; el monitor las detecta en
    // el RTL y el banco comprueba que se cubrieron (PASA / FALLA automatico).
    // ------------------------------------------------------------------------
    localparam [12:0] T0  = 13'h0001, T1  = 13'h0002, T2  = 13'h0004, T3  = 13'h0008,
                      T4  = 13'h0010, T5  = 13'h0020, T6  = 13'h0040, T7  = 13'h0080,
                      T8  = 13'h0100, T9  = 13'h0200, T10 = 13'h0400, T11 = 13'h0800,
                      T12 = 13'h1000;

    reg         cov_clr;
    wire [12:0] cov_rows;
    reg  [12:0] total_rows;
    integer     ri;
    integer     t0b_before;
    initial begin cov_clr = 1'b0; total_rows = 13'd0; t0b_before = 0; end

    asmd_cov_monitor u_cov (
        .clk(clk), .rst(rst), .state(dut.u_fsm_control.state), .start(start),
        .sclk_tick(dut.sclk_tick), .bit_done(dut.bit_done), .byte_done(dut.byte_done),
        .clr(cov_clr), .rows(cov_rows)
    );

    task case_begin;
        begin
            @(negedge clk); cov_clr = 1'b1;
            @(negedge clk); cov_clr = 1'b0;
        end
    endtask

    task case_end;
        input [12:0]     objetivo;
        input [8*10-1:0] etiqueta;
        reg   [12:0]     got;
        reg   [12:0]     miss;
        begin
            @(posedge clk); #1;
            got = cov_rows;
            $write("    Filas ASMD objetivo   :");
            if (objetivo == 13'd0) $write(" (ninguna: logica combinacional / datapath)");
            for (ri = 0; ri < 13; ri = ri + 1) if (objetivo[ri]) $write(" T%0d", ri);
            $write("\n    Filas ASMD ejercitadas:");
            if (got == 13'd0) $write(" (ninguna)");
            for (ri = 0; ri < 13; ri = ri + 1) if (got[ri]) $write(" T%0d", ri);
            $write("\n");
            total_rows = total_rows | got;
            if ((got & objetivo) == objetivo) begin
                $display("[PASA]  %0s cubre las filas ASMD objetivo", etiqueta);
                passed = passed + 1;
            end else begin
                miss = objetivo & ~got;
                $write("[FALLA] %0s no cubrio las filas ASMD, faltan:", etiqueta);
                for (ri = 0; ri < 13; ri = ri + 1) if (miss[ri]) $write(" T%0d", ri);
                $write("\n");
                failed = failed + 1;
            end
        end
    endtask

    task row_text;
        input integer i;
        begin
            case (i)
                0:  $write("cualquiera | rst = 1                        | IDLE     ");
                1:  $write("IDLE       | start = 0                      | IDLE     ");
                2:  $write("IDLE       | start = 1                      | LOAD_CMD ");
                3:  $write("LOAD_CMD   | sclk_tick = 0                  | LOAD_CMD ");
                4:  $write("LOAD_CMD   | sclk_tick = 1                  | SCLK_LOW ");
                5:  $write("SCLK_LOW   | sclk_tick = 0                  | SCLK_LOW ");
                6:  $write("SCLK_LOW   | sclk_tick = 1                  | SCLK_HIGH");
                7:  $write("SCLK_HIGH  | sclk_tick = 0                  | SCLK_HIGH");
                8:  $write("SCLK_HIGH  | tick & ~bit_done               | SCLK_LOW ");
                9:  $write("SCLK_HIGH  | tick & bit_done & ~byte_done   | SCLK_LOW ");
                10: $write("SCLK_HIGH  | tick & bit_done & byte_done    | STOP     ");
                11: $write("STOP       | sclk_tick = 0                  | STOP     ");
                12: $write("STOP       | sclk_tick = 1                  | IDLE     ");
                default: ;
            endcase
        end
    endtask

    task cov_table;
        integer j, faltan;
        begin
            $display("\n--- COBERTURA DE LA TABLA ASMD (README 3.5, filas T0-T12) ---");
            faltan = 0;
            for (j = 0; j < 13; j = j + 1) begin
                $write("  T%0d", j);
                if (j < 10) $write(" ");
                $write(" | ");
                row_text(j);
                $display(" | veces = %0d", u_cov.cnt[j]);
                if (u_cov.cnt[j] == 0) begin
                    faltan = faltan + 1;
                    $display("[FALLA] La fila T%0d de la tabla ASMD nunca se ejercito", j);
                end
            end
            check(faltan == 0, "Las 13 filas T0-T12 de la tabla ASMD fueron ejercitadas");
        end
    endtask

    // ------------------------------------------------------------------------
    // Secuencia de pruebas
    // ------------------------------------------------------------------------
    integer i;
    integer rises_before;
    reg     miso_old;

    initial begin
        $dumpfile("tb_spi_flash_controller.vcd");
        $dumpvars(0, tb_spi_flash_controller);

        passed = 0; failed = 0; total_rows = 13'd0; mosi_bytes = 0; frame_rises = 0; rise_cnt = 0;
        for (i = 0; i < 256; i = i + 1) flash_mem[i] = 8'hFF;
        flash_mem[8'h10] = 8'hA5;
        flash_mem[8'h11] = 8'h3C;
        flash_mem[8'h12] = 8'h7E;
        status_reg = 8'h02;           // WEL=1, BUSY=0

        rst = 1'b1; start = 1'b0; cs_hold = 1'b0;
        cmd = 8'h00; addr = 24'h0; tx_data = 8'h00; spi_miso = 1'b0;
        repeat (4) @(posedge clk);
        #1 rst = 1'b0;
        repeat (4) @(posedge clk);
        #1;

        // ---------------- CASO 1: reset / reposo (T0, T1) -------------------
        // Filas ASMD objetivo: T0, T1
        $display("\n--- CASO 1: reset sincrono y reposo IDLE ---");
        case_begin;
        // Un reset aplicado en reposo tambien recorre la fila T0
        @(negedge clk); rst = 1'b1;
        repeat (2) @(posedge clk);
        #1 rst = 1'b0;
        repeat (3) @(posedge clk);
        #1;
        check(spi_cs_n === 1'b1, "[T0/T1] IDLE: spi_cs_n = 1");
        check(spi_sclk === 1'b0, "[T0/T1] IDLE: spi_sclk = 0 (CPOL = 0)");
        check(busy === 1'b0 && done === 1'b0, "[T0] IDLE: busy = 0 y done = 0 tras reset");
        check(dut.u_fsm_control.state === 3'b000, "[T0/T1] IDLE: estado = 000");

        case_end(T0 | T1, "CASO 1");
        // ---------------- CASO 2: len = 1 (WREN 0x06) -----------------------
        // Filas ASMD objetivo: T2, T4-T8, T10-T12 (len = 1: sin T9)
        $display("\n--- CASO 2: len = 1 (WREN 0x06) ---");
        case_begin;
        run_frame(8'h06, 24'h000000, 8'h00, 1'b0);
        check(dut.u_datapath.len === 3'd1, "[T2] len decodificado = 1 para 0x06");
        check(frame_rises == 8,  "[T6] 8 flancos de subida de SCLK (1 byte)");
        check(mosi_bytes == 1 && mosi_log[0] === 8'h06, "[T4] MOSI = 0x06");
        check(done === 1'b1 && busy === 1'b0, "[T12] done = 1, busy = 0 al terminar");
        check(spi_cs_n === 1'b1 && spi_sclk === 1'b0, "[T12] CS# liberado y SCLK en bajo");

        case_end(T2 | T4 | T5 | T6 | T7 | T8 | T10 | T11 | T12, "CASO 2");
        // ---------------- CASO 3: len = 2 (RDSR 0x05) -----------------------
        // Filas ASMD objetivo: T2, T4-T12 (len = 2)
        $display("\n--- CASO 3: len = 2 (RDSR 0x05) ---");
        case_begin;
        run_frame(8'h05, 24'h000000, 8'h00, 1'b0);
        check(dut.u_datapath.len === 3'd2, "[T2] len decodificado = 2 para 0x05");
        check(frame_rises == 16, "[T6] 16 flancos de subida de SCLK (2 bytes)");
        check(rx_data === 8'h02, "[T10] rx_data = 0x02 (status register)");
        check(done === 1'b1 && busy === 1'b0, "[T12] done = 1, busy = 0 al terminar");

        case_end(T2 | T4 | T5 | T6 | T7 | T8 | T10 | T11 | T12 | T9, "CASO 3");
        // ---------------- CASO 4: len = 4 (Sector Erase 0x20) ---------------
        // Filas ASMD objetivo: T2, T4-T12 (len = 4)
        $display("\n--- CASO 4: len = 4 (Sector Erase 0x20) ---");
        case_begin;
        run_frame(8'h20, 24'h7F1234, 8'h00, 1'b0);
        check(dut.u_datapath.len === 3'd4, "[T2] len decodificado = 4 para 0x20");
        check(frame_rises == 32, "[T6] 32 flancos de subida de SCLK (4 bytes)");
        check(mosi_bytes == 4, "[T9] El esclavo recibio exactamente 4 bytes");
        check(mosi_log[0] === 8'h20 && mosi_log[1] === 8'h7F &&
              mosi_log[2] === 8'h12 && mosi_log[3] === 8'h34,
              "[T4/T9] MOSI = 20 7F 12 34 (cmd + addr MSB primero)");

        case_end(T2 | T4 | T5 | T6 | T7 | T8 | T10 | T11 | T12 | T9, "CASO 4");
        // ---------------- CASO 5: len = 5 (Read 0x03) -----------------------
        // Filas ASMD objetivo: T2, T4-T12 (len = 5)
        $display("\n--- CASO 5: len = 5 (Read Data 0x03 @ 0x000010) ---");
        case_begin;
        run_frame(8'h03, 24'h000010, 8'hFF, 1'b0);   // tx_data=0xFF: el HW debe enviar 0x00 de relleno
        check(dut.u_datapath.len === 3'd5, "[T2] len decodificado = 5 para 0x03");
        check(frame_rises == 40, "[T6] 40 flancos de subida de SCLK (5 bytes)");
        check(mosi_bytes == 5, "[T9] El esclavo recibio exactamente 5 bytes");
        check(mosi_log[0] === 8'h03 && mosi_log[1] === 8'h00 &&
              mosi_log[2] === 8'h00 && mosi_log[3] === 8'h10,
              "[T4/T9] MOSI = 03 00 00 10 (cmd + addr)");
        check(rx_data === 8'hA5, "[T10] rx_data = 0xA5 (byte leido de la Flash)");
        check(mosi_log[4] === 8'h00, "[T9] Byte de relleno de lectura = 0x00 (aunque tx_data=0xFF)");

        case_end(T2 | T4 | T5 | T6 | T7 | T8 | T10 | T11 | T12 | T9, "CASO 5");
        // ---------------- CASO 6: len = 5 (Page Program 0x02) ---------------
        // Filas ASMD objetivo: T2, T4-T12 (len = 5)
        $display("\n--- CASO 6: len = 5 (Page Program 0x02 con dato 0x5A) ---");
        case_begin;
        run_frame(8'h02, 24'h123456, 8'h5A, 1'b0);
        check(dut.u_datapath.len === 3'd5, "[T2] len decodificado = 5 para 0x02");
        check(frame_rises == 40, "[T6] 40 flancos de subida de SCLK (5 bytes)");
        check(mosi_log[0] === 8'h02 && mosi_log[1] === 8'h12 &&
              mosi_log[2] === 8'h34 && mosi_log[3] === 8'h56 &&
              mosi_log[4] === 8'h5A,
              "[T4/T9] MOSI = 02 12 34 56 5A (cmd + addr + dato)");

        case_end(T2 | T4 | T5 | T6 | T7 | T8 | T10 | T11 | T12 | T9, "CASO 6");
        // ---------------- CASO 7: retencion de done -------------------------
        // Filas ASMD objetivo: T1 (done se retiene en IDLE)
        $display("\n--- CASO 7: done retenido hasta un nuevo start ---");
        case_begin;
        check(done === 1'b1, "[T12] done = 1 justo al terminar");
        repeat (500) @(posedge clk);
        #1;
        check(done === 1'b1 && busy === 1'b0, "[T1] done sigue en 1 tras 500 ciclos sin start");
        // Un cambio de cs_hold / cmd / addr NO debe limpiar done
        cmd = 8'h06; addr = 24'h111111; cs_hold = 1'b0;
        repeat (20) @(posedge clk);
        #1;
        check(done === 1'b1, "[T1] done no se limpia por cambios en cmd/addr/cs_hold");

        case_end(T1, "CASO 7");
        // ---------------- CASO 8: start limpia done -------------------------
        // Filas ASMD objetivo: T2, T12 (start limpia done / done = 1)
        $display("\n--- CASO 8: el nuevo start limpia done y levanta busy ---");
        case_begin;
        mosi_bytes = 0; frame_rises = 0;
        cmd = 8'h06; addr = 24'h0; tx_data = 8'h00; cs_hold = 1'b0;
        pulse_start;
        // start dura 1 ciclo; la FSM debe responder en <= 2 ciclos
        repeat (2) @(posedge clk);
        #1;
        check(busy === 1'b1 && done === 1'b0, "[T2] tras start: busy = 1 y done = 0");
        wait_done;
        check(done === 1'b1 && busy === 1'b0, "[T12] al finalizar: done = 1 de nuevo");

        case_end(T2 | T12, "CASO 8");
        // ---------------- CASO 9: start ignorado mientras busy --------------
        // Filas ASMD objetivo: T7-T10 (start espurio ignorado en SCLK_LOW/HIGH)
        $display("\n--- CASO 9: start durante una trama en curso se ignora ---");
        case_begin;
        mosi_bytes = 0; frame_rises = 0;
        cmd = 8'h20; addr = 24'h000100; tx_data = 8'h00; cs_hold = 1'b0;
        pulse_start;
        repeat (60) @(posedge clk);
        cmd = 8'h06;
        pulse_start;                        // start espurio con busy = 1
        wait_done;
        check(frame_rises == 32 && mosi_bytes == 4,
              "[T7-T10] La trama de 4 bytes no se altero por el start espurio");
        check(mosi_log[0] === 8'h20, "[T7-T10] El comando original 0x20 se conservo");

        case_end(T7 | T8 | T9 | T10, "CASO 9");
        // ---------------- CASO 10: cs_hold y rafaga -------------------------
        // Filas ASMD objetivo: T1, T2, T12 (cs_hold)
        $display("\n--- CASO 10: cs_hold = 1 y lectura continua en rafaga ---");
        case_begin;
        run_frame(8'h03, 24'h000010, 8'h00, 1'b1);
        check(rx_data === 8'hA5, "[T10] Rafaga byte 0: rx_data = 0xA5");
        check(spi_cs_n === 1'b0, "[T12] cs_hold=1: spi_cs_n permanece en 0 tras la trama");
        check(spi_sclk === 1'b0, "[T12] cs_hold=1: spi_sclk vuelve a 0");
        repeat (30) @(posedge clk);
        #1;
        check(spi_cs_n === 1'b0, "[T1] cs_hold=1: CS# sigue en 0 en reposo");
        run_frame(8'h00, 24'h000000, 8'h00, 1'b1);   // len = 1 (byte de relleno)
        check(frame_rises == 8, "[T10] Rafaga byte 1: trama de 1 byte (8 flancos)");
        check(rx_data === 8'h3C, "[T10] Rafaga byte 1: rx_data = 0x3C (autoincremento)");
        check(spi_cs_n === 1'b0, "[T12] cs_hold=1: CS# sigue en 0 entre bytes");
        run_frame(8'h00, 24'h000000, 8'h00, 1'b0);   // ultimo byte, libera CS#
        check(rx_data === 8'h7E, "[T10] Rafaga byte 2: rx_data = 0x7E");
        check(spi_cs_n === 1'b1, "[T12] cs_hold=0: CS# liberado al cerrar la rafaga");

        case_end(T1 | T2 | T12, "CASO 10");
        // ---------------- CASO 11: sincronizador 2-FF -----------------------
        // Filas ASMD objetivo: (ninguna: 2-FF es camino de datos)
        $display("\n--- CASO 11: sincronizador 2-FF en spi_miso ---");
        case_begin;
        @(negedge clk);
        miso_old = dut.u_datapath.miso_sync;
        spi_miso = ~miso_old;
        @(posedge clk); #1;
        check(dut.u_datapath.miso_sync === miso_old,
              "Tras 1 ciclo miso_sync aun no cambia (1er FF)");
        @(posedge clk); #1;
        check(dut.u_datapath.miso_sync === ~miso_old,
              "Tras 2 ciclos miso_sync refleja spi_miso (2do FF)");
        spi_miso = 1'b0;

        case_end(13'd0, "CASO 11");
        // ---------------- CASO 12: reset a mitad de trama -------------------
        // Filas ASMD objetivo: T0 desde un estado distinto de IDLE, T2
        $display("\n--- CASO 12: reset a mitad de una trama ---");
        case_begin;
        t0b_before = u_cov.t0_busy;
        mosi_bytes = 0; frame_rises = 0;
        cmd = 8'h03; addr = 24'h000010; tx_data = 8'h00; cs_hold = 1'b0;
        pulse_start;
        repeat (70) @(posedge clk);
        @(negedge clk); rst = 1'b1;
        repeat (2) @(posedge clk);
        #1;
        check(spi_cs_n === 1'b1 && spi_sclk === 1'b0, "[T0] rst: CS# = 1 y SCLK = 0");
        check(busy === 1'b0 && done === 1'b0, "[T0] rst: busy = 0 y done = 0");
        check(dut.u_fsm_control.state === 3'b000, "[T0] rst: FSM de vuelta en IDLE");
        @(negedge clk); rst = 1'b0;
        repeat (4) @(posedge clk);
        run_frame(8'h06, 24'h0, 8'h00, 1'b0);
        check(frame_rises == 8 && mosi_log[0] === 8'h06 && done === 1'b1,
              "[T0>T2] Tras el reset, una trama nueva funciona con normalidad");

        check(u_cov.t0_busy > t0b_before, "[T0] el reset interrumpio una trama en curso (FSM fuera de IDLE)");
        case_end(T0 | T2, "CASO 12");
        cov_table;

        // ---------------- Verificaciones globales de Modo 0 -----------------
        $display("\n--- VERIFICACIONES GLOBALES DE SPI MODO 0 ---");
        check(viol_mosi_high == 0, "MOSI nunca cambia con SCLK en alto (CPHA = 0)");
        check(viol_sclk_idle == 0, "SCLK nunca en alto con CS# en alto (CPOL = 0)");
        check(period_bad == 0, "Periodo de SCLK = 8 ciclos de clk (3.375 MHz)");
        check(setup_min >= (4.0*T_CLK - 0.05),
              "Establecimiento de MOSI >= T_half (148 ns) antes del flanco de subida");
        check(st_seen === 5'b11111, "Se visitaron los 5 estados de la FSM");

        $display("\n====================================================");
        $display(" RESUMEN spi_flash_controller: %0d PASA | %0d FALLA", passed, failed);
        $display("====================================================");
        if (failed == 0) $display("RESULTADO GLOBAL: PASA");
        else             $display("RESULTADO GLOBAL: FALLA");
        $finish;
    end

    initial begin
        #8000000;
        $display("[FALLA] Watchdog: la simulacion excedio el tiempo maximo");
        $finish;
    end

endmodule
