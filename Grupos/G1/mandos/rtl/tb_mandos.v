// tb_mandos: testbench de peripheral_mandos manejado POR EL BUS, como lo hace el femtoRV32.
// Cada caso ejercita transferencias del ASMD (sección 3.6: R0-R11, D0-D11, B0-B9) y comprueba los
// criterios de la sección 2.5. Imita a la ESP32 de la consola en la línea serie.
// Al final cuenta cuántas veces se ejecutó cada transferencia; si alguna queda en 0, NO PASA.
// Escribe tb_mandos.vcd para GTKWave (vista mandos.gtkw).
// Reloj: 27 MHz, el de la Tang Nano 9K.
`timescale 1ns / 1ps

module tb_mandos;
    parameter integer CLK_HZ = 27_000_000;           // reloj de 27 MHz
    localparam integer BAUD  = 115_200;
    localparam integer CPB   = CLK_HZ / BAUD;        // 234 ciclos por bit (27 MHz)
    localparam integer HALF  = CPB / 2;
    localparam integer TMAX  = CLK_HZ / 1000;        // plazo de 1 ms
    localparam real    TCLK  = 1.0e9 / CLK_HZ;       // ns
    localparam real    TBIT0 = 1.0e9 / BAUD;         // 8680,6 ns

    // ---------------------------------------------------------------- DUT
    reg         clk = 1'b0, reset = 1'b1, cs = 1'b0, rd = 1'b0, wr = 1'b0;
    reg  [31:0] addr = 32'h0047_0000, d_in = 32'h0;
    reg         uart_rx = 1'b1;
    wire [31:0] d_out, joy1, joy2;
    wire [3:0]  status;

    always #(TCLK / 2) clk = ~clk;

    peripheral_mandos #(.CLK_HZ(CLK_HZ), .BAUD(BAUD)) dut (
        .clk(clk), .reset(reset), .d_in(d_in), .cs(cs), .addr(addr),
        .rd(rd), .wr(wr), .d_out(d_out), .uart_rx(uart_rx),
        .joy1_data(joy1), .joy2_data(joy2), .status(status));

    // ---------------------------------------------------------------- resultados
    integer bien = 0, mal = 0;
    task comprobar(input cond, input [8*72-1:0] texto);
        begin
            if (cond) bien = bien + 1;
            else begin
                mal = mal + 1;
                $display("  FALLA  t=%0t ns  %0s", $time, texto);
            end
        end
    endtask

    task igual(input [8*72-1:0] texto, input [31:0] obtenido, input [31:0] esperado);
        begin
            comprobar(obtenido === esperado, texto);
            if (obtenido === esperado) $display("  ok     %0s = %h", texto, obtenido);
            else                       $display("         obtenido %h, esperado %h", obtenido, esperado);
        end
    endtask

    // ---------------------------------------------------------------- contadores por transferencia
    // Se miran los valores ANTES del flanco, igual que en el ASMD.
    integer nR[0:11], nD[0:11], nB[0:9];
    integer i;
    initial for (i = 0; i < 12; i = i + 1) begin nR[i] = 0; nD[i] = 0; if (i < 10) nB[i] = 0; end

    wire [2:0]  rs   = dut.u_uart.r_state;
    wire [8:0]  rc   = dut.u_uart.r_cnt;
    wire [2:0]  ri   = dut.u_uart.r_idx;
    wire        rin  = dut.u_uart.rx_in;
    wire [1:0]  ds   = dut.des.state;
    wire [2:0]  di   = dut.des.idx;
    wire        rv   = dut.des.rx_valid;
    wire        rfe  = dut.des.rx_frame_err;
    wire [7:0]  rdat = dut.des.rx_data;
    wire [7:0]  xl   = dut.des.xor_l;
    wire [7:0]  jl   = dut.des.jug_l;
    wire [31:0] esp  = dut.des.espera;

    always @(posedge clk) begin
        if (reset) begin nR[0] = nR[0] + 1; nD[0] = nD[0] + 1; nB[0] = nB[0] + 1; end
        else begin
            // R: receptor UART 8N1
            nR[1] = nR[1] + 1;
            case (rs)
                3'd0: nR[2] = nR[2] + 1;
                3'd1: if (rc != HALF-1) nR[3]  = nR[3]  + 1;
                      else if (!rin)    nR[4]  = nR[4]  + 1;
                      else              nR[5]  = nR[5]  + 1;
                3'd2: if (rc != CPB-1)  nR[6]  = nR[6]  + 1;
                      else if (ri != 7) nR[7]  = nR[7]  + 1;
                      else              nR[8]  = nR[8]  + 1;
                3'd3: if (rc != CPB-1)  nR[6]  = nR[6]  + 1;
                      else if (rin)     nR[9]  = nR[9]  + 1;
                      else              nR[10] = nR[10] + 1;
                3'd4: if (rin)          nR[11] = nR[11] + 1;
            endcase
            // D: desempaquetador
            if (rfe) nD[1] = nD[1] + 1;
            else if (rv) begin
                case (ds)
                    2'd0: if (rdat == 8'hAA) nD[2] = nD[2] + 1; else nD[3] = nD[3] + 1;
                    2'd1: if (di != 3'd6)    nD[4] = nD[4] + 1; else nD[5] = nD[5] + 1;
                    2'd2: if (rdat != xl)    nD[6] = nD[6] + 1;
                          else if (jl == 1)  nD[7] = nD[7] + 1;
                          else if (jl == 2)  nD[8] = nD[8] + 1;
                          else               nD[9] = nD[9] + 1;
                endcase
            end else if (ds != 2'd0) begin
                if (esp != TMAX-1) nD[10] = nD[10] + 1; else nD[11] = nD[11] + 1;
            end
            // B: adaptador de bus y STATUS
            if (dut.p1_nuevo)     nB[1] = nB[1] + 1;
            if (dut.p2_nuevo)     nB[2] = nB[2] + 1;
            if (dut.rx_frame_err) nB[3] = nB[3] + 1;
            if (dut.val_err)      nB[4] = nB[4] + 1;
            if (cs && rd) case (addr[3:0])
                4'h0: nB[5] = nB[5] + 1;
                4'h4: nB[6] = nB[6] + 1;
                4'h8: nB[7] = nB[7] + 1;
                default: nB[8] = nB[8] + 1;
            endcase
            else nB[9] = nB[9] + 1;
        end
    end

    // ---------------------------------------------------------------- criterios que se revisan en cada flanco
    // 2.5-a  rx_valid y rx_frame_err nunca valen 1 a la vez.
    // 2.5-b  p1_nuevo / p2_nuevo llegan exactamente 1 ciclo después del rx_valid del checksum.
    // 2.5-c  La bandera de STATUS sube 1 ciclo después de p1_nuevo / p2_nuevo.
    // 2.5-d  Los 5 campos de un jugador cambian en el mismo flanco (no hay X nueva con Y vieja).
    reg        rv_antes = 1'b0, p1n_antes = 1'b0, p2n_antes = 1'b0;
    reg [31:0] joy1_antes = 32'h0, joy2_antes = 32'h0;
    always @(posedge clk) begin
        if (!reset) begin
            comprobar(!(dut.rx_valid && dut.rx_frame_err), "2.5-a rx_valid y rx_frame_err a la vez");
            if (dut.p1_nuevo || dut.p2_nuevo) comprobar(rv_antes, "2.5-b publicar 1 ciclo despues de rx_valid");
            if (p1n_antes) comprobar(status[0] == 1'b1, "2.5-c P1_VALID 1 ciclo despues de p1_nuevo");
            if (p2n_antes) comprobar(status[1] == 1'b1, "2.5-c P2_VALID 1 ciclo despues de p2_nuevo");
            if (joy1 != joy1_antes) comprobar(dut.p1_nuevo, "2.5-d JOY1 cambia solo al publicar J1");
            if (joy2 != joy2_antes) comprobar(dut.p2_nuevo, "2.5-d JOY2 cambia solo al publicar J2");
        end
        rv_antes   <= dut.rx_valid;
        p1n_antes  <= dut.p1_nuevo;
        p2n_antes  <= dut.p2_nuevo;
        joy1_antes <= joy1;
        joy2_antes <= joy2;
    end

    // 2.5-e  rx_valid sale 9,5 bits después del flanco de bajada del start (mitad del bit de parada),
    //        con un margen de 5 ciclos por el sincronizador y la máquina. Solo con el reloj nominal.
    real t_start = 0.0, t_rx;
    reg  linea_antes = 1'b1, midiendo = 1'b0;
    real tbit = TBIT0;
    always @(uart_rx) begin
        if (linea_antes && !uart_rx && (!midiendo || dut.u_uart.r_state == 3'd0)) begin t_start = $realtime; midiendo = 1'b1; end
        linea_antes = uart_rx;
    end
    always @(posedge clk) if (dut.rx_valid || dut.rx_frame_err || reset) begin
        if (dut.rx_valid && midiendo && tbit == TBIT0) begin
            t_rx = $realtime - t_start;
            comprobar(t_rx > 9.5 * TBIT0 - TCLK && t_rx < 9.5 * TBIT0 + 5 * TCLK,
                      "2.5-e rx_valid a la mitad del bit de parada");
        end
        midiendo = 1'b0;
    end

    // ---------------------------------------------------------------- la ESP32 de la consola
    task enviar_byte(input [7:0] b, input stop);
        integer k;
        begin
            uart_rx = 1'b0;          #(tbit);
            for (k = 0; k < 8; k = k + 1) begin uart_rx = b[k]; #(tbit); end
            uart_rx = stop;          #(tbit);
            uart_rx = 1'b1;
        end
    endtask

    task enviar_trama(input [7:0] jug, seq, x, y, sh, pu);
        begin
            enviar_byte(8'hAA, 1); enviar_byte(jug, 1); enviar_byte(seq, 1);
            enviar_byte(x, 1);     enviar_byte(y, 1);   enviar_byte(sh, 1);
            enviar_byte(pu, 1);    enviar_byte(jug ^ seq ^ x ^ y ^ sh ^ pu, 1);
            #(2 * TBIT0);
        end
    endtask

    // ---------------------------------------------------------------- acceso al bus (como el femtoRV32)
    // cs y rd duran un ciclo; d_out se carga en ese flanco y se lee en el ciclo siguiente.
    task leer(input [3:0] off, output [31:0] dato);
        begin
            @(negedge clk); addr = 32'h0047_0000 | off; cs = 1; rd = 1;
            @(negedge clk); cs = 0; rd = 0;
            dato = d_out;
        end
    endtask

    task escribir(input [3:0] off, input [31:0] v);
        begin
            @(negedge clk); addr = 32'h0047_0000 | off; cs = 1; wr = 1; d_in = v;
            @(negedge clk); cs = 0; wr = 0;
        end
    endtask

    // ---------------------------------------------------------------- casos
    reg [31:0] v, antes;
    initial begin
        $dumpfile("tb_mandos.vcd");
        $dumpvars(0, tb_mandos);
        $display("tb_mandos: clk = %0d Hz, %0d ciclos por bit, plazo = %0d ciclos", CLK_HZ, CPB, TMAX);

        #(20 * TCLK) reset = 1'b0;
        #(3 * TBIT0);

        $display("Caso 1: reset");
        leer(4'h0, v); igual("JOY1 tras el reset", v, 32'h0);
        leer(4'h8, v); igual("STATUS tras el reset", v, 32'h0);

        $display("Caso 2: trama de J1 (seq 0x11, X -100, Y +50, shield 1, punch 0)");
        enviar_trama(8'd1, 8'h11, 8'h9C, 8'h32, 8'd1, 8'd0);
        leer(4'h0, v); igual("JOY1", v, 32'h11_01_32_9C);
        leer(4'h8, v); igual("STATUS = P1_VALID", v, 32'h1);

        $display("Caso 3: trama de J2 (seq 200, X +127, Y -127, shield 0, punch 1)");
        enviar_trama(8'd2, 8'd200, 8'h7F, 8'h81, 8'd0, 8'd1);
        leer(4'h4, v); igual("JOY2", v, 32'hC8_02_81_7F);
        leer(4'h8, v); igual("STATUS = P1_VALID | P2_VALID", v, 32'h3);

        $display("Caso 4: basura antes de la cabecera");
        enviar_byte(8'h55, 1); enviar_byte(8'h00, 1);
        enviar_trama(8'd1, 8'h12, 8'h05, 8'hFB, 8'd0, 8'd1);
        leer(4'h0, v); igual("JOY1 (basura ignorada)", v, 32'h12_02_FB_05);

        $display("Caso 5: 0xAA dentro de los datos (X = 0xAA)");
        enviar_trama(8'd1, 8'h13, 8'hAA, 8'h00, 8'd1, 8'd1);
        leer(4'h0, v); igual("JOY1 (se toma por posicion)", v, 32'h13_03_00_AA);

        $display("Caso 6: checksum malo");
        antes = joy1;
        enviar_byte(8'hAA,1); enviar_byte(8'd1,1); enviar_byte(8'h14,1); enviar_byte(8'h10,1);
        enviar_byte(8'h20,1); enviar_byte(8'd0,1); enviar_byte(8'd0,1);  enviar_byte(8'h00,1);
        #(2 * TBIT0);
        leer(4'h0, v); igual("JOY1 no cambia", v, antes);
        leer(4'h8, v); igual("STATUS con CHECKSUM_ERROR", v, 32'hB);

        $display("Caso 7: jugador 3 con checksum correcto");
        enviar_trama(8'd3, 8'h15, 8'h01, 8'h02, 8'd0, 8'd0);
        leer(4'h0, v); igual("JOY1 no cambia", v, antes);
        leer(4'h4, v); igual("JOY2 no cambia", v, 32'hC8_02_81_7F);

        $display("Caso 8: trama cortada (3 bytes) y 1,5 ms de silencio");
        enviar_byte(8'hAA,1); enviar_byte(8'd2,1); enviar_byte(8'h16,1);
        #(1_500_000);
        enviar_trama(8'd2, 8'h17, 8'h11, 8'h22, 8'd1, 8'd0);
        leer(4'h4, v); igual("JOY2 (resincroniza)", v, 32'h17_01_22_11);

        $display("Caso 9: byte con bit de parada en 0 a mitad de trama");
        enviar_byte(8'hAA,1); enviar_byte(8'd1,1); enviar_byte(8'h18,0);
        uart_rx = 1'b0; #(3 * TBIT0); uart_rx = 1'b1; #(2 * TBIT0);   // línea pegada en 0
        enviar_trama(8'd1, 8'h19, 8'hF0, 8'h0F, 8'd0, 8'd0);
        leer(4'h0, v); igual("JOY1 despues del error", v, 32'h19_00_0F_F0);
        leer(4'h8, v); igual("STATUS con UART_ERROR", v, 32'hF);

        $display("Caso 10: pulso falso de 1 us en reposo");
        uart_rx = 1'b0; #1000; uart_rx = 1'b1; #(3 * TBIT0);
        enviar_trama(8'd1, 8'h1A, 8'h01, 8'h01, 8'd0, 8'd0);
        leer(4'h0, v); igual("JOY1 (pulso ignorado)", v, 32'h1A_00_01_01);

        $display("Caso 11: offset reservado y escritura");
        leer(4'hC, v); igual("offset 0xC lee 0", v, 32'h0);
        escribir(4'h0, 32'hDEAD_BEEF);
        leer(4'h0, v); igual("JOY1 (escritura ignorada)", v, 32'h1A_00_01_01);

        $display("Caso 12: reloj de la ESP32 2 %% lento y 2 %% rapido");
        tbit = TBIT0 * 1.02;
        enviar_trama(8'd2, 8'h1B, 8'h40, 8'hC0, 8'd1, 8'd1);
        leer(4'h4, v); igual("JOY2 con +2 %", v, 32'h1B_03_C0_40);
        tbit = TBIT0 * 0.98;
        enviar_trama(8'd2, 8'h1C, 8'hC0, 8'h40, 8'd0, 8'd0);
        leer(4'h4, v); igual("JOY2 con -2 %", v, 32'h1C_00_40_C0);
        tbit = TBIT0;

        $display("Caso 13: reset a mitad de trama");
        enviar_byte(8'hAA,1); enviar_byte(8'd1,1);
        @(negedge clk) reset = 1'b1; #(5 * TCLK); @(negedge clk) reset = 1'b0;
        leer(4'h0, v); igual("JOY1 en 0", v, 32'h0);
        leer(4'h8, v); igual("STATUS en 0", v, 32'h0);
        #(10 * TBIT0);
        enviar_trama(8'd1, 8'h1D, 8'h7F, 8'h7F, 8'd1, 8'd1);
        leer(4'h0, v); igual("JOY1 despues del reset", v, 32'h1D_03_7F_7F);

        // ------------------------------------------------------------ cobertura del ASMD
        $display("\nVeces que se ejecuto cada transferencia del ASMD:");
        $write("  R:"); for (i = 0; i < 12; i = i + 1) $write(" R%0d=%0d", i, nR[i]); $write("\n");
        $write("  D:"); for (i = 0; i < 12; i = i + 1) $write(" D%0d=%0d", i, nD[i]); $write("\n");
        $write("  B:"); for (i = 0; i < 10; i = i + 1) $write(" B%0d=%0d", i, nB[i]); $write("\n");
        for (i = 0; i < 12; i = i + 1) begin
            comprobar(nR[i] != 0, "una transferencia R nunca se ejecuto");
            comprobar(nD[i] != 0, "una transferencia D nunca se ejecuto");
            if (i < 10) comprobar(nB[i] != 0, "una transferencia B nunca se ejecuto");
        end

        $display("\n%0d comprobaciones, %0d fallas", bien + mal, mal);
        if (mal == 0) $display("PASA");
        else          $display("NO PASA");
        $finish;
    end
endmodule
