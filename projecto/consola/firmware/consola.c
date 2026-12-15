// =============================================================================
// consola.c — Diagnóstico de la consola completa
//
// Prueba cada periférico y escribe el resultado por la UART del PC:
//   GPIO      los LEDs repiten los botones
//   MULT      7 x 6
//   AUDIO     un pitido de 440 Hz durante 0,2 s (G5)
//   PANTALLA  barras de colores y un marco (G4)
//   FLASH     lee los primeros 8 bytes de la flash con el comando 0x03 (solo lee) (G2)
//   MANDOS    escribe STATUS, JOY1 y JOY2 cada medio segundo (G1)
//
// Compilar y cargar:   make syn BOARD=tangnano9k PROG=consola && make config BOARD=tangnano9k
// Ver el resultado:    make terminal BOARD=tangnano9k
// Simular:             make sim-consola PROG=consola ARGS=+escenario=consola
// =============================================================================
#include "soc.h"

// ----------------------------------------------------------------- registros
#define AUDIO_FREQ     REG(0x00430000)
#define AUDIO_VOL      REG(0x00430004)
#define AUDIO_CONTROL  REG(0x00430008)

#define PANT_CONTROL   REG(0x00440000)
#define PANT_FRAME     REG(0x00440010)
#define PANT_PIXEL(i)  REG(0x00444000 + ((i) << 2))   // i = 64*y + x

#define FLASH_CTRL     REG(0x00450000)   // [0] start  [8] busy  [9] done
#define FLASH_CMD_ADDR REG(0x00450004)   // [31:24] comando  [23:0] dirección
#define FLASH_RX       REG(0x0045000C)   // [7:0] byte leído

#define MANDO_J1       REG(0x00470000)
#define MANDO_J2       REG(0x00470004)
#define MANDOS_ESTADO  REG(0x00470008)

#define GPIO_LEDS      REG(GPIO_BASE + 0x04)
#define GPIO_BOTONES   REG(GPIO_BASE + 0x08)

static inline uint32_t ciclos(void) {
  uint32_t c;
  __asm__ volatile("rdcycle %0" : "=r"(c));
  return c;
}

static void esperar_ciclos(uint32_t n) {
  uint32_t t0 = ciclos();
  while (ciclos() - t0 < n) GPIO_LEDS = GPIO_BOTONES;
}

// Lee un byte de la flash. Devuelve -1 si el periférico no termina.
static int flash_leer(uint32_t dir) {
  FLASH_CMD_ADDR = (0x03u << 24) | (dir & 0xFFFFFF);
  FLASH_CTRL = 1;                                 // start
  uint32_t t0 = ciclos();
  while (!(FLASH_CTRL & (1u << 9))) {             // esperar done
    if (ciclos() - t0 > 100000) return -1;
  }
  return FLASH_RX & 0xFF;
}

int main(void) {
  imprimir("\r\nConsola: diagnostico de perifericos\r\n");

  // MULT
  imprimir("MULT     7 x 6 = ");
  imprimir_dec(mult_hw(7, 6));
  imprimir("\r\n");

  // AUDIO: 440 Hz, FREQ = 440 * 65536 / 46875 = 615
  imprimir("AUDIO    440 Hz durante 0,2 s\r\n");
  AUDIO_VOL = 80;
  AUDIO_FREQ = 615;
  AUDIO_CONTROL = 1;
  // esperar_ciclos(5400000);   // 0,2 s a 27 MHz
  // AUDIO_VOL = 32;
  // esperar_ciclos(450000);
  // AUDIO_VOL = 16;
  // esperar_ciclos(450000);
  // AUDIO_VOL = 0;
  // AUDIO_CONTROL = 0;

  // PANTALLA: 8 barras verticales de colores y marco blanco
  PANT_CONTROL = 1;
  for (int y = 0; y < 64; y++) {
    for (int x = 0; x < 64; x++) {
      uint32_t color = (uint32_t)x >> 3;
      if (x == 0 || x == 63 || y == 0 || y == 63) color = 7;
      PANT_PIXEL((y << 6) + x) = color;
    }
  }
  uint32_t f0 = PANT_FRAME;
  esperar_ciclos(1000000);
  imprimir("PANTALLA barras de colores; FRAME paso de ");
  imprimir_dec(f0);
  imprimir(" a ");
  imprimir_dec(PANT_FRAME);
  imprimir(PANT_FRAME != f0 ? " (barre)\r\n" : " (NO BARRE)\r\n");

  // FLASH: solo lectura, no se borra ni se escribe nada
  imprimir("FLASH    bytes 0 a 7:");
  for (uint32_t d = 0; d < 8; d++) {
    int b = flash_leer(d);
    imprimir(" ");
    if (b < 0) {
      imprimir("sin respuesta");
      break;
    }
    imprimir_hex((uint32_t)b);
  }
  imprimir("\r\n");

  // MANDOS: cada medio segundo
  imprimir("MANDOS   STATUS / JOY1 / JOY2 (X Y boton golpe secuencia)\r\n");
  while (1) {
    imprimir("  ");
    imprimir_hex(MANDOS_ESTADO);
    imprimir(" / ");
    imprimir_hex(MANDO_J1);
    imprimir(" / ");
    imprimir_hex(MANDO_J2);
    imprimir("\r\n");
    esperar_ciclos(13500000);   // 0,5 s a 27 MHz
  }
}
