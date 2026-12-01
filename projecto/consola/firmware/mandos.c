// =============================================================================
// mandos.c — Prueba del periférico de mandos (G1) en 0x0047_0000
//
// Espera a que lleguen tramas de los dos jugadores y muestra por la UART lo que
// leyó de JOY1_DATA, JOY2_DATA y STATUS.
//
// Simular (el testbench hace de ESP32 y envía una trama de cada jugador):
//   make sim PROG=mandos ARGS=+mandos
// En la tarjeta: make syn BOARD=tangnano9k PROG=mandos, y luego make terminal.
// =============================================================================
#include "soc.h"

static void imprimir_int(int n) {
  if (n < 0) {
    uart_putc('-');
    n = -n;
  }
  imprimir_dec((uint32_t)n);
}

static void mostrar(const char *nombre, uint32_t r) {
  imprimir(nombre);
  imprimir(" X=");      imprimir_int(MANDO_X(r));
  imprimir(" Y=");      imprimir_int(MANDO_Y(r));
  imprimir(" shield="); imprimir_dec(MANDO_SHIELD(r));
  imprimir(" punch=");  imprimir_dec(MANDO_PUNCH(r));
  imprimir(" seq=");    imprimir_dec(MANDO_SEQ(r));
  imprimir("  (");      imprimir_hex(r);
  imprimir(")\r\n");
}

int main(void) {
  imprimir("Prueba de mandos (G1)\r\n");

  uint32_t listos = MANDOS_P1_VALID | MANDOS_P2_VALID;
  while ((MANDOS_STATUS & listos) != listos) {}   // esperar a los dos jugadores

  mostrar("J1:", MANDOS_JOY1);
  mostrar("J2:", MANDOS_JOY2);
  imprimir("STATUS: ");
  imprimir_hex(MANDOS_STATUS);
  imprimir("\r\n");

  while (1) {}
}
