// antirrebote: limpia un botón activo en bajo (0 = presionado).
// Un botón mecánico rebota unos milisegundos al presionarlo y al soltarlo: la entrada
// salta entre 0 y 1 varias veces. Este módulo sincroniza la entrada con dos registros
// y solo cambia la salida cuando la entrada lleva CICLOS ciclos seguidos con el nuevo
// valor. Con 270 000 ciclos a 27 MHz son 10 ms, más que lo que dura un rebote.
module antirrebote #(
    parameter integer CICLOS = 270_000      // cabe en 19 bits: 2^19 = 524 288
) (
    input  wire clk,
    input  wire entrada,                    // el botón: 0 = presionado
    output reg  presionado = 1'b0           // 1 = presionado y estable
);
    reg [1:0]  sync   = 2'b11;              // el botón suelto vale 1
    reg [18:0] cuenta = 19'd0;

    always @(posedge clk) begin
        sync <= {sync[0], entrada};
        if (!sync[1] == presionado)         // la entrada ya dice lo mismo que la salida
            cuenta <= 19'd0;
        else if (cuenta == CICLOS - 1) begin // la entrada cambió y se quedó así 10 ms
            presionado <= !sync[1];
            cuenta     <= 19'd0;
        end else
            cuenta <= cuenta + 1'b1;
    end
endmodule
