// pantalla.h
#ifndef PANTALLA_H
#define PANTALLA_H

#include <stdint.h>
#include "juego.h"

// los 8 colores de la pantalla del G4: {R,G,B}
#define NEGRO    0
#define AZUL     1
#define VERDE    2
#define CIAN     3
#define ROJO     4
#define MAGENTA  5
#define AMARILLO 6
#define BLANCO   7

extern uint8_t pantalla[64 * 64];

void dibujar(juego_t *g);  // pantalla de la pelea
void rect(int x, int y, int w, int h, uint8_t color);
void texto(int x, int y, const char *s, uint8_t color);  // letras de 3x5

#endif
