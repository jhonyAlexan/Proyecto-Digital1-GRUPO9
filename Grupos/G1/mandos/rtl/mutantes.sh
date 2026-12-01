#!/usr/bin/env bash
# Prueba de que el testbench detecta errores reales: mete 5 fallas a propósito en copias
# del RTL y comprueba que tb_mandos.v termina en NO PASA con cada una. Uso: make mutantes
set -u
TMP=$(mktemp -d)
correr() {
  iverilog -g2012 -o $TMP/m.vvp tb_mandos.v $TMP/perip_mandos.v $TMP/uart_8n1.v $TMP/desempaquetador.v || return
  local r; r=$( (cd $TMP && vvp -n m.vvp) | grep -E "fallas")   # corre en $TMP: no pisa tb_mandos.vcd
  if [ "$r" != "${r%, 0 fallas}" ]; then echo "  NO DETECTADA"; else echo "  detectada ($r)"; fi
}
limpiar() { cp perip_mandos.v uart_8n1.v desempaquetador.v $TMP/; }
limpiar; sed -i 's/if (rx_data != xor_l) begin/if (1'"'"'b0) begin/' $TMP/desempaquetador.v
echo "M1 (D6) no se revisa el checksum";                         correr
limpiar; sed -i 's/p1_shield, p1_y, p1_x};/p1_shield, p1_x, p1_y};/' $TMP/perip_mandos.v
echo "M2 (B5) X e Y intercambiados en JOY1_DATA";                 correr
limpiar; sed -i 's/r_sh  <= {rx_in, r_sh\[7:1\]};/r_sh  <= {r_sh[6:0], rx_in};/' $TMP/uart_8n1.v
echo "M3 (R7, R8) se recibe MSB primero";                        correr
limpiar; sed -i 's/if (espera == T_MAX_CICLOS - 1) begin/if (1'"'"'b0) begin/' $TMP/desempaquetador.v
echo "M4 (D11) no hay plazo de 1 ms";                            correr
limpiar; sed -i 's/R_ESPERA: if (rx_in) r_state <= R_IDLE;/R_ESPERA: r_state <= R_IDLE;/' $TMP/uart_8n1.v
echo "M5 (R11) no se espera la linea en 1 tras stop = 0";        correr
rm -rf $TMP
