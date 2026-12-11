// ============================================================================
// Archivo: Grupos/G2/rtl/tb/tb_peripheral_spi_flash.v
// Descripcion: Banco de pruebas autoverificado del adaptador MMIO
//              peripheral_spi_flash (con el controlador real y un modelo de
//              Flash). Valida los criterios de aceptacion del issue:
//                1) Decodificacion local one-hot de offsets 0x00/04/08/0C.
//                2) Pulso start de UN ciclo al escribir bit[0] en 0x00 con busy=0.
//                3) d_out registrada: solo cambia en el flanco de cs && rd.
//              Ademas: proteccion de escritura con busy=1, lectura inmediata
//              de estado tras start (sin 'done' viejo) y flujo extremo a extremo.
// Uso:   iverilog -g2005 -Wall -s tb_peripheral_spi_flash -o tb_perip.vvp \
//            spi_flash_controller.v peripheral_spi_flash.v \
//            tb/tb_peripheral_spi_flash.v
//        vvp tb_perip.vvp
// ============================================================================
`timescale 1ns / 1ps

module tb_peripheral_spi_flash;

    localparam real CLK_HALF = 18.5185;   // 27 MHz

    localparam [31:0] REG_CTRL_STAT = 32'h0045_0000;
    localparam [31:0] REG_CMD_ADDR  = 32'h0045_0004;
    localparam [31:0] REG_TX_DATA   = 32'h0045_0008;
    localparam [31:0] REG_RX_DATA   = 32'h0045_000C;

    reg         clk;
    reg         rst;
    reg         cs;
    reg         rd;
    reg  [31:0] addr;
    reg  [31:0] d_in;
    reg  [3:0]  wmask;
    wire [31:0] d_out;
    wire        spi_cs_n, spi_sclk, spi_mosi;
    reg         spi_miso;

    integer passed, failed;

    peripheral_spi_flash #(.TICK_DIV(4)) dut (
        .clk(clk), .rst(rst), .cs(cs), .rd(rd), .addr(addr), .d_in(d_in),
        .wmask(wmask), .d_out(d_out),
        .spi_cs_n(spi_cs_n), .spi_sclk(spi_sclk), .spi_mosi(spi_mosi),
        .spi_miso(spi_miso)
    );

    initial clk = 1'b0;
    always #(CLK_HALF) clk = ~clk;

    task check;
        input            ok;
        input [8*100-1:0] msg;
        begin
            if (ok) begin $display("[PASA]  %0s", msg); passed = passed + 1; end
            else    begin $display("[FALLA] %0s", msg); failed = failed + 1; end
        end
    endtask

    // ------------------------------------------------------------------------
    // Decodificador local, probado de forma aislada (one-hot)
    // ------------------------------------------------------------------------
    reg         dec_cs;
    reg  [15:0] dec_addr;
    wire [3:0]  dec_sel;
    peripheral_spi_flash_addr_decoder u_dec_probe (
        .cs(dec_cs), .addr(dec_addr), .sel(dec_sel)
    );

    // ------------------------------------------------------------------------
    // Modelo de Flash SPI (Modo 0): lee 0xA5 en 0x10, 0x3C en 0x11
    // ------------------------------------------------------------------------
    reg [7:0]  flash_mem [0:255];
    integer    rise_cnt;
    reg [7:0]  s_shift, s_cmd;
    reg [23:0] s_addr;
    integer    kk;

    always @(negedge spi_cs_n) begin
        rise_cnt = 0; s_shift = 8'h00; s_cmd = 8'h00; s_addr = 24'h0;
        spi_miso <= 1'b0;
    end
    always @(posedge spi_sclk) if (!spi_cs_n) begin
        s_shift  = {s_shift[6:0], spi_mosi};
        rise_cnt = rise_cnt + 1;
        if ((rise_cnt % 8) == 0) case (rise_cnt / 8)
            1: s_cmd = s_shift;
            2: s_addr[23:16] = s_shift;
            3: s_addr[15:8]  = s_shift;
            4: s_addr[7:0]   = s_shift;
            default: ;
        endcase
    end
    always @(negedge spi_sclk) if (!spi_cs_n) begin
        if (s_cmd == 8'h03 && rise_cnt >= 32) begin
            kk = rise_cnt - 32;
            spi_miso <= flash_mem[(s_addr[7:0] + (kk / 8)) & 8'hFF][7 - (kk % 8)];
        end else
            spi_miso <= 1'b0;
    end

    // ------------------------------------------------------------------------
    // Monitor del pulso start (senal interna del adaptador)
    // ------------------------------------------------------------------------
    integer start_cycles;   // ciclos totales con start = 1
    integer start_events;   // pulsos (flancos de subida de start)
    integer start_run;      // longitud del pulso actual
    integer start_max_run;  // pulso mas largo observado
    reg     start_prev;

    initial begin
        start_cycles = 0; start_events = 0; start_run = 0; start_max_run = 0;
        start_prev = 1'b0;
    end

    always @(posedge clk) begin
        if (dut.start_pulse === 1'b1) begin
            start_cycles = start_cycles + 1;
            if (!start_prev) begin
                start_events = start_events + 1;
                start_run    = 1;
            end else
                start_run = start_run + 1;
            if (start_run > start_max_run) start_max_run = start_run;
        end
        start_prev <= dut.start_pulse;
    end

    // ------------------------------------------------------------------------
    // Tareas de bus (mismo protocolo que el SoC: dato valido en el flanco)
    // ------------------------------------------------------------------------
    task bus_write;
        input [31:0] a;
        input [31:0] data;
        input [3:0]  mask;
        begin
            @(negedge clk);
            cs = 1'b1; rd = 1'b0; wmask = mask; addr = a; d_in = data;
            @(posedge clk); #1;
            cs = 1'b0; wmask = 4'b0000; d_in = 32'd0;
        end
    endtask

    // Dos escrituras en ciclos consecutivos (peor caso para el pulso start)
    task bus_write_b2b;
        input [31:0] a1; input [31:0] d1;
        input [31:0] a2; input [31:0] d2;
        begin
            @(negedge clk);
            cs = 1'b1; rd = 1'b0; wmask = 4'b1111; addr = a1; d_in = d1;
            @(posedge clk); #1;
            addr = a2; d_in = d2;
            @(posedge clk); #1;
            cs = 1'b0; wmask = 4'b0000; d_in = 32'd0;
        end
    endtask

    task bus_read;
        input  [31:0] a;
        output [31:0] data;
        begin
            @(negedge clk);
            cs = 1'b1; rd = 1'b1; wmask = 4'b0000; addr = a;
            @(posedge clk); #1;
            data = d_out;
            cs = 1'b0; rd = 1'b0;
        end
    endtask

    // Sondea CTRL_STAT sin esperar nada tras el start (como haria el firmware)
    task poll_done;
        output [31:0] st;
        integer g;
        begin
            g = 0; st = 32'd0;
            while (st[9] == 1'b0 && g < 3000) begin
                bus_read(REG_CTRL_STAT, st);
                g = g + 1;
            end
            if (g >= 3000) check(1'b0, "Timeout esperando done=1");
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
        .clk(clk), .rst(rst), .state(dut.u_spi_core.u_fsm_control.state), .start(dut.u_spi_core.start),
        .sclk_tick(dut.u_spi_core.sclk_tick), .bit_done(dut.u_spi_core.bit_done), .byte_done(dut.u_spi_core.byte_done),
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
    integer i, ev_before, cyc_before;
    reg [31:0] r, r2, snap;
    reg        dec_ok;
    reg [3:0]  exp_sel;
    reg [15:0] probe_offsets [0:15];

    initial begin
        $dumpfile("tb_peripheral_spi_flash.vcd");
        $dumpvars(0, tb_peripheral_spi_flash);

        passed = 0; failed = 0; total_rows = 13'd0;
        for (i = 0; i < 256; i = i + 1) flash_mem[i] = 8'hFF;
        flash_mem[8'h10] = 8'hA5;
        flash_mem[8'h11] = 8'h3C;

        rst = 1'b1; cs = 1'b0; rd = 1'b0; wmask = 4'b0000;
        addr = 32'd0; d_in = 32'd0; spi_miso = 1'b0;
        dec_cs = 1'b0; dec_addr = 16'd0;
        repeat (4) @(posedge clk);
        #1 rst = 1'b0;
        repeat (3) @(posedge clk);
        #1;

        // ================== CASO 1: decodificador one-hot ==================
        // Filas ASMD objetivo: (ninguna: decodificador combinacional)
        $display("\n--- CASO 1: decodificador local one-hot (0x00, 0x04, 0x08, 0x0C) ---");
        case_begin;
        dec_cs = 1'b1;
        dec_addr = 16'h0000; #1; check(dec_sel === 4'b0001, "offset 0x00 -> SPI_CTRL_STAT (0001)");
        dec_addr = 16'h0004; #1; check(dec_sel === 4'b0010, "offset 0x04 -> SPI_CMD_ADDR  (0010)");
        dec_addr = 16'h0008; #1; check(dec_sel === 4'b0100, "offset 0x08 -> SPI_TX_DATA   (0100)");
        dec_addr = 16'h000C; #1; check(dec_sel === 4'b1000, "offset 0x0C -> SPI_RX_DATA   (1000)");

        probe_offsets[0]  = 16'h0001; probe_offsets[1]  = 16'h0002;
        probe_offsets[2]  = 16'h0003; probe_offsets[3]  = 16'h0005;
        probe_offsets[4]  = 16'h0010; probe_offsets[5]  = 16'h0014;
        probe_offsets[6]  = 16'h001C; probe_offsets[7]  = 16'h0100;
        probe_offsets[8]  = 16'h0104; probe_offsets[9]  = 16'h1000;
        probe_offsets[10] = 16'h8000; probe_offsets[11] = 16'h8004;
        probe_offsets[12] = 16'hFFFC; probe_offsets[13] = 16'h0040;
        probe_offsets[14] = 16'h0080; probe_offsets[15] = 16'h0010;
        dec_ok = 1'b1;
        for (i = 0; i < 16; i = i + 1) begin
            dec_addr = probe_offsets[i]; #1;
            if (dec_sel !== 4'b0000) dec_ok = 1'b0;
        end
        check(dec_ok, "Offsets no mapeados / alias (0x01..0xFFFC) -> sel = 0000");

        dec_ok = 1'b1;
        dec_cs = 1'b0;
        for (i = 0; i < 4; i = i + 1) begin
            dec_addr = i * 4; #1;
            if (dec_sel !== 4'b0000) dec_ok = 1'b0;
        end
        check(dec_ok, "cs = 0 -> ningun registro seleccionado (sel = 0000)");
        dec_cs = 1'b1;
        dec_ok = 1'b1;
        for (i = 0; i < 4; i = i + 1) begin
            dec_addr = i * 4; #1;
            if (!(dec_sel != 4'b0000 && (dec_sel & (dec_sel - 4'b0001)) == 4'b0000))
                dec_ok = 1'b0;
        end
        check(dec_ok, "Cada offset valido activa exactamente 1 bit (one-hot)");

        case_end(13'd0, "CASO 1");
        // ================== CASO 2: reset y lectura de registros =============
        // Filas ASMD objetivo: T1 (accesos a registros en reposo)
        $display("\n--- CASO 2: reset y lectura/escritura de registros ---");
        case_begin;
        bus_read(REG_CTRL_STAT, r); check(r === 32'h0000_0000, "Tras reset: CTRL_STAT = 0");
        bus_read(REG_CMD_ADDR,  r); check(r === 32'h0000_0000, "Tras reset: CMD_ADDR  = 0");
        bus_read(REG_TX_DATA,   r); check(r === 32'h0000_0000, "Tras reset: TX_DATA   = 0");
        bus_read(REG_RX_DATA,   r); check(r === 32'h0000_0000, "Tras reset: RX_DATA   = 0");

        bus_write(REG_CMD_ADDR, 32'h0312_3456, 4'b1111);
        bus_read (REG_CMD_ADDR, r);
        check(r === 32'h0312_3456, "CMD_ADDR: cmd[31:24]=0x03, addr[23:0]=0x123456");
        bus_write(REG_TX_DATA, 32'hFFFF_FFAB, 4'b1111);
        bus_read (REG_TX_DATA, r);
        check(r === 32'h0000_00AB, "TX_DATA: solo [7:0] se almacena (0xAB)");
        bus_write(REG_RX_DATA, 32'h1234_5678, 4'b1111);
        bus_read (REG_RX_DATA, r);
        check(r === 32'h0000_0000, "RX_DATA es de solo lectura (escritura ignorada)");

        bus_write(REG_CTRL_STAT, 32'h0000_0002, 4'b1111);   // cs_hold=1, sin start
        bus_read (REG_CTRL_STAT, r);
        check(r === 32'h0000_0002, "CTRL_STAT: cs_hold en bit[1], bit[0] siempre 0");
        bus_write(REG_CTRL_STAT, 32'h0000_0000, 4'b1111);
        bus_read (REG_CTRL_STAT, r);
        check(r === 32'h0000_0000, "CTRL_STAT: cs_hold vuelve a 0");

        bus_read(32'h0045_0010, r);
        check(r === 32'h0000_0000, "Lectura de offset no mapeado (0x10) devuelve 0");

        // wmask = 0 y cs = 0 no escriben
        bus_write(REG_CMD_ADDR, 32'hAAAA_AAAA, 4'b0000);
        bus_read (REG_CMD_ADDR, r);
        check(r === 32'h0312_3456, "wmask = 0000: no escribe");
        @(negedge clk); cs = 1'b0; wmask = 4'b1111; addr = REG_CMD_ADDR; d_in = 32'hBBBB_BBBB;
        @(posedge clk); #1; wmask = 4'b0000;
        bus_read (REG_CMD_ADDR, r);
        check(r === 32'h0312_3456, "cs = 0: no escribe aunque haya wmask");
        bus_write(REG_CMD_ADDR, 32'h0000_0001, 4'b0001);    // sb: cualquier byte activo escribe
        bus_read (REG_CMD_ADDR, r);
        check(r === 32'h0000_0001, "wmask = 0001 (cualquier byte) habilita la escritura");

        case_end(T1, "CASO 2");
        // ================== CASO 3: pulso start de 1 ciclo ==================
        // Filas ASMD objetivo: T1, T2, T4-T8, T10-T12 (start genera una trama WREN)
        $display("\n--- CASO 3: pulso start de 1 ciclo (bit[0] en 0x0045_0000, busy=0) ---");
        case_begin;
        bus_write(REG_CMD_ADDR, {8'h06, 24'h000000}, 4'b1111);      // WREN, len = 1
        ev_before = start_events; cyc_before = start_cycles;
        bus_write(REG_CTRL_STAT, 32'h0000_0001, 4'b1111);
        repeat (6) @(posedge clk); #1;
        check(start_events - ev_before == 1 && start_cycles - cyc_before == 1,
              "[T2] Escribir bit[0]=1 con busy=0 -> exactamente 1 pulso de 1 ciclo");
        check(start_max_run == 1, "[T2] El pulso start nunca dura mas de 1 ciclo");
        poll_done(r);
        check(r[9:8] === 2'b10, "[T12] Trama WREN termina: done=1, busy=0");

        // Escrituras que NO deben generar start
        ev_before = start_events;
        bus_write(REG_CTRL_STAT, 32'h0000_0000, 4'b1111);   // bit[0]=0
        bus_write(REG_CTRL_STAT, 32'h0000_0002, 4'b1111);   // solo cs_hold
        bus_write(REG_CMD_ADDR,  32'h0000_0001, 4'b1111);   // bit0=1 pero otro registro
        bus_write(REG_TX_DATA,   32'h0000_0001, 4'b1111);
        bus_write(REG_CTRL_STAT, 32'h0000_0001, 4'b0000);   // wmask = 0
        @(negedge clk); cs = 1'b0; wmask = 4'b1111; addr = REG_CTRL_STAT; d_in = 32'h1;
        @(posedge clk); #1; wmask = 4'b0000;                // cs = 0
        repeat (6) @(posedge clk); #1;
        check(start_events == ev_before,
              "[T1] Sin start: bit[0]=0, otro registro, wmask=0 o cs=0");
        bus_write(REG_CTRL_STAT, 32'h0000_0000, 4'b1111);   // restaura cs_hold=0

        // Dos escrituras de start en ciclos consecutivos -> un solo pulso
        bus_write(REG_CMD_ADDR, {8'h06, 24'h000000}, 4'b1111);
        ev_before = start_events; cyc_before = start_cycles;
        bus_write_b2b(REG_CTRL_STAT, 32'h1, REG_CTRL_STAT, 32'h1);
        repeat (8) @(posedge clk); #1;
        check(start_events - ev_before == 1 && start_cycles - cyc_before == 1,
              "[T2] 2 escrituras de start en ciclos consecutivos -> 1 solo pulso de 1 ciclo");
        poll_done(r);

        case_end(T1 | T2 | T4 | T5 | T6 | T7 | T8 | T10 | T11 | T12, "CASO 3");
        // ================== CASO 4: start ignorado con busy=1 ===============
        // Filas ASMD objetivo: T7-T10 (start ignorado y registros protegidos con busy = 1)
        $display("\n--- CASO 4: start ignorado y registros protegidos con busy=1 ---");
        case_begin;
        bus_write(REG_CMD_ADDR, {8'h20, 24'h7F0000}, 4'b1111);      // Sector Erase, len = 4
        bus_write(REG_TX_DATA, 32'h0000_0077, 4'b1111);
        bus_write(REG_CTRL_STAT, 32'h0000_0001, 4'b1111);
        repeat (40) @(posedge clk); #1;                             // trama en curso
        bus_read(REG_CTRL_STAT, r);
        check(r[8] === 1'b1 && r[9] === 1'b0, "[T7-T10] Durante la trama: busy=1, done=0");
        ev_before = start_events;
        bus_write(REG_CTRL_STAT, 32'h0000_0001, 4'b1111);           // start con busy=1
        repeat (4) @(posedge clk); #1;
        check(start_events == ev_before, "[T7-T10] start con busy=1 NO genera pulso");
        bus_write(REG_CMD_ADDR, 32'hEE12_3456, 4'b1111);            // escritura con busy=1
        bus_write(REG_TX_DATA,  32'h0000_00EE, 4'b1111);
        poll_done(r);
        bus_read(REG_CMD_ADDR, r2);
        check(r2 === {8'h20, 24'h7F0000}, "[T7-T10] CMD_ADDR protegido: escritura con busy=1 ignorada");
        bus_read(REG_TX_DATA, r2);
        check(r2 === 32'h0000_0077, "[T7-T10] TX_DATA protegido: escritura con busy=1 ignorada");

        case_end(T7 | T8 | T9 | T10, "CASO 4");
        // ================== CASO 5: d_out registrada =========================
        // Filas ASMD objetivo: T1 (d_out es logica del adaptador, no de la FSM)
        $display("\n--- CASO 5: d_out registrada durante lecturas (cs && rd) ---");
        case_begin;
        bus_write(REG_CMD_ADDR, 32'h0312_3456, 4'b1111);
        bus_write(REG_TX_DATA,  32'h0000_00AB, 4'b1111);
        bus_read (REG_TX_DATA, r);                                  // d_out = 0xAB
        check(r === 32'h0000_00AB, "Lectura de TX_DATA = 0xAB");
        snap = d_out;
        @(negedge clk);
        cs = 1'b1; rd = 1'b1; wmask = 4'b0000; addr = REG_CMD_ADDR; // nueva lectura
        #(CLK_HALF - 3.0);                                          // justo antes del flanco
        check(d_out === snap,
              "d_out NO cambia combinacionalmente: sigue igual antes del flanco");
        @(posedge clk); #1;
        check(d_out === 32'h0312_3456, "d_out se actualiza en el flanco de cs && rd");
        cs = 1'b0; rd = 1'b0;
        addr = REG_TX_DATA;                                         // cambia direccion sin rd
        repeat (3) @(posedge clk); #1;
        check(d_out === 32'h0312_3456, "d_out se mantiene estable cuando rd = 0");
        @(negedge clk); cs = 1'b1; rd = 1'b0; addr = REG_RX_DATA;   // cs sin rd
        repeat (2) @(posedge clk); #1;
        check(d_out === 32'h0312_3456, "cs = 1 sin rd: d_out no cambia");
        @(negedge clk); cs = 1'b0; rd = 1'b1; addr = REG_TX_DATA;   // rd sin cs
        repeat (2) @(posedge clk); #1;
        check(d_out === 32'h0312_3456, "rd = 1 sin cs: d_out no cambia");
        rd = 1'b0;

        case_end(T1, "CASO 5");
        // ================== CASO 6: lectura inmediata tras start ============
        // Filas ASMD objetivo: T1, T2, T12 (handshake start / busy / done)
        $display("\n--- CASO 6: lectura inmediata tras start (sin 'done' viejo) ---");
        case_begin;
        bus_write(REG_CMD_ADDR, {8'h06, 24'h000000}, 4'b1111);
        bus_write(REG_CTRL_STAT, 32'h0000_0001, 4'b1111);
        poll_done(r);                                               // done = 1 retenido
        check(r[9] === 1'b1, "[T12] Estado previo: done = 1 retenido");
        bus_write(REG_CMD_ADDR, {8'h06, 24'h000000}, 4'b1111);
        bus_write(REG_CTRL_STAT, 32'h0000_0001, 4'b1111);
        bus_read (REG_CTRL_STAT, r);                                // lectura inmediata
        check(r[9:8] === 2'b01,
              "[T2] Lectura inmediata tras start: busy=1 y done=0 (no el done viejo)");
        poll_done(r);
        check(r[9:8] === 2'b10, "[T12] Al terminar: done=1, busy=0");
        repeat (300) @(posedge clk); #1;
        bus_read(REG_CTRL_STAT, r);
        check(r[9:8] === 2'b10, "[T1] done sigue retenido en 1 sin nuevo start");

        case_end(T1 | T2 | T12, "CASO 6");
        // ================== CASO 7: flujo extremo a extremo =================
        // Filas ASMD objetivo: T2, T9, T10, T12 (lectura de Flash de 5 bytes y rafaga cs_hold)
        $display("\n--- CASO 7: lectura de Flash extremo a extremo (0x03 @ 0x10) ---");
        case_begin;
        bus_write(REG_TX_DATA,  32'h0000_0000, 4'b1111);
        bus_write(REG_CMD_ADDR, {8'h03, 24'h000010}, 4'b1111);
        bus_write(REG_CTRL_STAT, 32'h0000_0001, 4'b1111);
        poll_done(r);                                               // sin esperas artificiales
        bus_read(REG_RX_DATA, r);
        check(r === 32'h0000_00A5, "[T10] SPI_RX_DATA = 0xA5 leido de la Flash");

        bus_write(REG_CMD_ADDR, {8'h03, 24'h000010}, 4'b1111);
        bus_write(REG_CTRL_STAT, 32'h0000_0003, 4'b1111);           // cs_hold = 1
        poll_done(r);
        check(spi_cs_n === 1'b0, "[T12] cs_hold=1: spi_cs_n permanece en 0");
        bus_write(REG_CMD_ADDR, {8'h00, 24'h000000}, 4'b1111);      // 1 byte de relleno
        bus_write(REG_CTRL_STAT, 32'h0000_0001, 4'b1111);           // cs_hold = 0
        poll_done(r);
        bus_read(REG_RX_DATA, r);
        check(r === 32'h0000_003C, "[T10] Rafaga: segundo byte = 0x3C");
        check(spi_cs_n === 1'b1, "[T12] cs_hold=0: spi_cs_n liberado");

        case_end(T2 | T9 | T10 | T12, "CASO 7");
        // ================== CASO 8: reset =====================================
        // Filas ASMD objetivo: T0 (reset del adaptador y del nucleo)
        $display("\n--- CASO 8: reset limpia registros ---");
        case_begin;
        @(negedge clk); rst = 1'b1;
        repeat (2) @(posedge clk); #1 rst = 1'b0;
        repeat (2) @(posedge clk); #1;
        bus_read(REG_CMD_ADDR, r);  check(r === 32'h0, "Reset: CMD_ADDR = 0");
        bus_read(REG_CTRL_STAT, r); check(r === 32'h0, "[T0] Reset: CTRL_STAT = 0 (busy=0, done=0)");

        case_end(T0, "CASO 8");
        cov_table;

        $display("\n====================================================");
        $display(" RESUMEN peripheral_spi_flash: %0d PASA | %0d FALLA", passed, failed);
        $display("====================================================");
        if (failed == 0) $display("RESULTADO GLOBAL: PASA");
        else             $display("RESULTADO GLOBAL: FALLA");
        $finish;
    end

    initial begin
        #12000000;
        $display("[FALLA] Watchdog: la simulacion excedio el tiempo maximo");
        $finish;
    end

endmodule
