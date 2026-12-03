// =============================================================================
// pixel.c — Programa mínimo para la pantalla HUB75 (G4)
//
// Dibuja un píxel rojo en (x, y) = (10, 20), una línea verde y enciende el
// barrido. En la simulación del SoC (make sim-soc) se ve la escritura en
//   0x0044_4000 + 4·(64·y + x) = 0x0044_4000 + 4·1290 = 0x0044_5428

// =============================================================================
#include "soc.h"
#include "hub75.h"

int main(void) {
    pantalla_pixel(10, 20, COLOR_ROJO);          // escribe en 0x0044_5428

    for (int x = 0; x < 64; x++)                 // línea verde en la fila 40
        pantalla_pixel(x, 40, COLOR_VERDE);

    pantalla_brillo(512);
    pantalla_encender();
    pantalla_esperar_cuadro();                   // espera un cuadro completo

    imprimir("Pixel (10,20) en 0x00445428. FRAME = ");
    imprimir_dec(HUB75_FRAME);
    imprimir("\r\n");
    while (1) { }
}
