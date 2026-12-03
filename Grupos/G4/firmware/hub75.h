// =============================================================================
// hub75.h — Pantalla HUB75 64x64 (G4): registros y funciones para el juego
//
// Uso:  #include "soc.h"   (UART, REG, ...)
//       #include "hub75.h"

#ifndef HUB75_H
#define HUB75_H

#include <stdint.h>

#ifndef REG
#define REG(dir) (*(volatile uint32_t *)(dir))
#endif

// -------------------------------------------------------- PANTALLA HUB75 ----
// Panel 64x64, color RGB111 (8 colores). Región 0x0044 (chip 4).
// Ver Grupos/G4/rtl/peripheral_hub75.v
#define HUB75_BASE     0x00440000
#define HUB75_CONTROL  REG(HUB75_BASE + 0x0000)  // [0] EN: 1 enciende y barre
#define HUB75_BRIGHT   REG(HUB75_BASE + 0x0004)  // [9:0] brillo (0..1023, reset 512)
#define HUB75_STATUS   REG(HUB75_BASE + 0x0008)  // [0] BUSY: barrido activo
#define HUB75_FRAME    REG(HUB75_BASE + 0x0010)  // cuadros mostrados
// Ventana del framebuffer: píxel (x, y) en 0x0044_4000 + 4 * (64 * y + x)
#define HUB75_FB(x, y) REG(HUB75_BASE + 0x4000 + ((((uint32_t)(y) << 6) | (uint32_t)(x)) << 2))

// Colores {R,G,B}
#define COLOR_NEGRO    0
#define COLOR_AZUL     1
#define COLOR_VERDE    2
#define COLOR_CIAN     3
#define COLOR_ROJO     4
#define COLOR_MAGENTA  5
#define COLOR_AMARILLO 6
#define COLOR_BLANCO   7

// ================================================ Funciones de la pantalla ===

// Enciende el panel (configura el driver y empieza a barrer)
static inline void pantalla_encender(void) { HUB75_CONTROL = 1; }

// Apaga el panel al terminar la fila en curso (la imagen se conserva)
static inline void pantalla_apagar(void) { HUB75_CONTROL = 0; }

// Brillo de 0 (apagado) a 1023 (máximo)
static inline void pantalla_brillo(uint32_t b) { HUB75_BRIGHT = b; }

// Pinta un píxel. Fuera de la pantalla no hace nada.
static inline void pantalla_pixel(int x, int y, uint32_t color) {
  if (x < 0 || x > 63 || y < 0 || y > 63) return;
  HUB75_FB(x, y) = color;
}

// Llena la pantalla con un color
static inline void pantalla_limpiar(uint32_t color) {
  volatile uint32_t *fb = &HUB75_FB(0, 0);
  for (int i = 0; i < 64 * 64; i++) fb[i] = color;
}

// Espera a que termine el cuadro actual (para animar sin parpadeo)
static inline void pantalla_esperar_cuadro(void) {
  uint32_t f = HUB75_FRAME;
  while (HUB75_FRAME == f) {}
}

#endif
