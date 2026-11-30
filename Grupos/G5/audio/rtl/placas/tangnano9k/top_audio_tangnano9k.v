// top_audio_tangnano9k: prueba del periférico de audio en la Tang Nano 9K, sin procesador.
// Una secuencia corta hace lo mismo que hará el programa en C: escribe FREQ, VOL y CONTROL
// por el bus del periférico. Arranca en La4 y cada vez que se presiona S2 suena la nota
// siguiente de la escala de Do (Do4 a Do5). S1 es el reset.
module top_audio_tangnano9k #(
    parameter integer CICLOS_REBOTE = 270_000   // 10 ms a 27 MHz para filtrar el rebote de S2
) (
    input  wire       clk,          // 27 MHz (pin 52)
    input  wire       btn_s1,       // S1, reset: vale 0 al presionar (pin 4)
    input  wire       btn_s2,       // S2, nota siguiente: vale 0 al presionar (pin 3)
    output wire       audio_bclk,   // a BCLK del MAX98357A (pin 25)
    output wire       audio_lrclk,  // a LRC del MAX98357A (pin 26)
    output wire       audio_din,    // a DIN del MAX98357A (pin 27)
    output wire [5:0] led           // LEDs de la tarjeta: 0 = encendido
);
    localparam [6:0] VOL_PRUEBA = 7'd32;   // volumen bajo para la primera prueba (máximo 127)

    // ------------------------------------------------------------------ reset
    // rst vale 1 durante 16 ciclos al encender y mientras S1 esté presionado.
    reg [1:0] s1_sync  = 2'b11;
    reg [3:0] arranque = 4'd0;
    reg       rst      = 1'b1;

    always @(posedge clk) begin
        s1_sync <= {s1_sync[0], btn_s1};
        if (!s1_sync[1]) begin
            arranque <= 4'd0;
            rst      <= 1'b1;
        end else if (arranque != 4'd15) begin
            arranque <= arranque + 1'b1;
            rst      <= 1'b1;
        end else begin
            rst      <= 1'b0;
        end
    end

    // ------------------------------------------------------------------ botón S2
    // Sincronizador de dos flip-flops, filtro de rebote y detector del flanco de bajada.
    reg [1:0]  s2_sync    = 2'b11;
    reg        s2_estable = 1'b1;
    reg        s2_antes   = 1'b1;
    reg [18:0] cuenta_rebote = 19'd0;
    wire       s2_presionado = s2_antes && !s2_estable;   // pasó de 1 a 0: se acaba de presionar

    always @(posedge clk) begin
        s2_sync <= {s2_sync[0], btn_s2};
        if (s2_sync[1] == s2_estable)
            cuenta_rebote <= 19'd0;
        else if (cuenta_rebote == CICLOS_REBOTE - 1) begin
            s2_estable    <= s2_sync[1];
            cuenta_rebote <= 19'd0;
        end else
            cuenta_rebote <= cuenta_rebote + 1'b1;
        s2_antes <= s2_estable;
    end

    // ------------------------------------------------------------------ notas
    // FREQ = f · 65536 / 46875, redondeado (sección 1.2 del README de audio).
    reg [2:0]  nota;
    reg [15:0] freq_nota;

    always @(*) begin
        case (nota)
            3'd0:    freq_nota = 16'd366;   // Do4  261,63 Hz -> 261,78 Hz
            3'd1:    freq_nota = 16'd411;   // Re4  293,66 Hz -> 293,97 Hz
            3'd2:    freq_nota = 16'd461;   // Mi4  329,63 Hz -> 329,73 Hz
            3'd3:    freq_nota = 16'd488;   // Fa4  349,23 Hz -> 349,04 Hz
            3'd4:    freq_nota = 16'd548;   // Sol4 392,00 Hz -> 391,96 Hz
            3'd5:    freq_nota = 16'd615;   // La4  440,00 Hz -> 439,88 Hz
            3'd6:    freq_nota = 16'd690;   // Si4  493,88 Hz -> 493,53 Hz
            default: freq_nota = 16'd732;   // Do5  523,25 Hz -> 523,57 Hz
        endcase
    end

    // ------------------------------------------------------------------ escrituras en el bus
    // Tres escrituras seguidas, una por ciclo, igual que AUDIO_FREQ = ...; AUDIO_VOL = ...;
    // AUDIO_CONTROL = 1; en C. Después espera a que se presione S2.
    localparam [1:0] ESC_FREQ = 2'd0, ESC_VOL = 2'd1, ESC_CONTROL = 2'd2, ESPERA = 2'd3;
    reg [1:0]  paso;
    reg        cs, wr;
    reg [3:0]  addr;
    reg [31:0] d_in;

    always @(posedge clk) begin
        if (rst) begin
            paso <= ESC_FREQ;
            nota <= 3'd5;                      // arranca en La4
            cs   <= 1'b0;
            wr   <= 1'b0;
            addr <= 4'h0;
            d_in <= 32'd0;
        end else begin
            cs <= 1'b0;                        // cada escritura dura un solo ciclo
            wr <= 1'b0;
            case (paso)
                ESC_FREQ: begin
                    cs <= 1'b1; wr <= 1'b1; addr <= 4'h0; d_in <= {16'd0, freq_nota};
                    paso <= ESC_VOL;
                end
                ESC_VOL: begin
                    cs <= 1'b1; wr <= 1'b1; addr <= 4'h4; d_in <= {25'd0, VOL_PRUEBA};
                    paso <= ESC_CONTROL;
                end
                ESC_CONTROL: begin
                    cs <= 1'b1; wr <= 1'b1; addr <= 4'h8; d_in <= 32'd1;
                    paso <= ESPERA;
                end
                ESPERA: if (s2_presionado) begin
                    nota <= nota + 1'b1;
                    paso <= ESC_FREQ;
                end
            endcase
        end
    end

    // ------------------------------------------------------------------ periférico de audio
    peripheral_audio #(.CICLOS_BCLK(18)) u_audio (
        .clk(clk), .rst(rst), .cs(cs), .rd(1'b0), .wr(wr), .addr(addr), .d_in(d_in),
        .d_out(), .ack(),
        .audio_bclk(audio_bclk), .audio_lrclk(audio_lrclk), .audio_din(audio_din)
    );

    // ------------------------------------------------------------------ LEDs
    // LED 0 a 2: la nota en binario (5 = La4). LED 5: parpadea si el reloj corre.
    reg [24:0] latido = 25'd0;
    always @(posedge clk) latido <= latido + 1'b1;

    assign led = ~{latido[24], 2'b00, nota};
endmodule
