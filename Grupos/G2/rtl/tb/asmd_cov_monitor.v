// ============================================================================
// Archivo: Grupos/G2/rtl/tb/asmd_cov_monitor.v
// Descripcion: Monitor de cobertura de la tabla ASMD de spi_fsm_control
//              (README G2, seccion 3.5, filas T0-T12). En cada flanco de clk
//              identifica que fila de la tabla se ejecuta, a partir de
//              (estado actual, condicion de transicion), y la acumula.
//
//   Fila | Estado    | Condicion                           | Siguiente
//   -----+-----------+-------------------------------------+----------
//   T0   | cualquiera| rst = 1                             | IDLE
//   T1   | IDLE      | rst = 0 & start = 0                 | IDLE
//   T2   | IDLE      | rst = 0 & start = 1                 | LOAD_CMD
//   T3   | LOAD_CMD  | sclk_tick = 0                       | LOAD_CMD
//   T4   | LOAD_CMD  | sclk_tick = 1                       | SCLK_LOW
//   T5   | SCLK_LOW  | sclk_tick = 0                       | SCLK_LOW
//   T6   | SCLK_LOW  | sclk_tick = 1                       | SCLK_HIGH
//   T7   | SCLK_HIGH | sclk_tick = 0                       | SCLK_HIGH
//   T8   | SCLK_HIGH | sclk_tick & ~bit_done               | SCLK_LOW
//   T9   | SCLK_HIGH | sclk_tick & bit_done & ~byte_done   | SCLK_LOW
//   T10  | SCLK_HIGH | sclk_tick & bit_done & byte_done    | STOP
//   T11  | STOP      | sclk_tick = 0                       | STOP
//   T12  | STOP      | sclk_tick = 1                       | IDLE
//
// Uso en un testbench (las entradas se conectan por referencia jerarquica):
//   - 'clr' en 1 durante un ciclo borra 'rows' (inicio de un caso de prueba).
//   - 'rows[n]' = 1 indica que la fila Tn se ejercito desde el ultimo 'clr'.
//   - 'cnt[n]' cuenta las veces que se ejercito Tn en toda la simulacion.
//   - 't0_busy' cuenta los reset aplicados con la FSM fuera de IDLE.
// ============================================================================
`timescale 1ns / 1ps

module asmd_cov_monitor (
    input  wire       clk,
    input  wire       rst,
    input  wire [2:0] state,
    input  wire       start,
    input  wire       sclk_tick,
    input  wire       bit_done,
    input  wire       byte_done,
    input  wire       clr,
    output reg  [12:0] rows
);

    localparam [2:0] S_IDLE = 3'b000, S_LOAD = 3'b001, S_LOW = 3'b010,
                     S_HIGH = 3'b011, S_STOP = 3'b100;

    integer cnt [0:12];
    integer t0_busy;
    integer k;
    reg [12:0] hit;

    initial begin
        rows    = 13'd0;
        t0_busy = 0;
        for (k = 0; k < 13; k = k + 1) cnt[k] = 0;
    end

    // Fila ejecutada en el ciclo actual (valores previos al flanco de clk)
    always @(*) begin
        hit = 13'd0;
        if (rst === 1'b1) begin
            hit[0] = 1'b1;
        end else begin
            case (state)
                S_IDLE: if (start === 1'b1) hit[2] = 1'b1;
                        else                hit[1] = 1'b1;
                S_LOAD: if (sclk_tick === 1'b1) hit[4] = 1'b1;
                        else                    hit[3] = 1'b1;
                S_LOW:  if (sclk_tick === 1'b1) hit[6] = 1'b1;
                        else                    hit[5] = 1'b1;
                S_HIGH: if (sclk_tick !== 1'b1)        hit[7]  = 1'b1;
                        else if (bit_done !== 1'b1)    hit[8]  = 1'b1;
                        else if (byte_done !== 1'b1)   hit[9]  = 1'b1;
                        else                           hit[10] = 1'b1;
                S_STOP: if (sclk_tick === 1'b1) hit[12] = 1'b1;
                        else                    hit[11] = 1'b1;
                default: ;
            endcase
        end
    end

    always @(posedge clk) begin
        for (k = 0; k < 13; k = k + 1)
            if (hit[k]) cnt[k] = cnt[k] + 1;
        if (rst === 1'b1 && state !== S_IDLE) t0_busy = t0_busy + 1;
        if (clr) rows <= 13'd0;
        else     rows <= rows | hit;
    end

endmodule
