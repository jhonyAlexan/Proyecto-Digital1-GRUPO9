// =============================================================================
// video.c — "Video" de prueba para el panel HUB75 64x64 (pantalla completa)

#include "soc.h"
#ifndef HUB75_BASE          
#include "hub75.h"
#endif

// ------------------------------------------------------------ Ajustes ---
#ifndef BRILLO
#define BRILLO        96     // 0..1023. 96 = ~8 % del tiempo de cada fila
#endif
#define CUADROS_PASO  22     // 678 Hz / 22 = ~30 cuadros por segundo
#define DURACION      180    // cuadros por escena (~6 s)

// Seno de 0 a 255 (una vuelta) en -127..127, sin multiplicar ni usar float
static const int8_t seno[256] = {
       0,    3,    6,    9,   12,   16,   19,   22,   25,   28,   31,   34,   37,   40,   43,   46,
      49,   51,   54,   57,   60,   63,   65,   68,   71,   73,   76,   78,   81,   83,   85,   88,
      90,   92,   94,   96,   98,  100,  102,  104,  106,  107,  109,  111,  112,  113,  115,  116,
     117,  118,  120,  121,  122,  122,  123,  124,  125,  125,  126,  126,  126,  127,  127,  127,
     127,  127,  127,  127,  126,  126,  126,  125,  125,  124,  123,  122,  122,  121,  120,  118,
     117,  116,  115,  113,  112,  111,  109,  107,  106,  104,  102,  100,   98,   96,   94,   92,
      90,   88,   85,   83,   81,   78,   76,   73,   71,   68,   65,   63,   60,   57,   54,   51,
      49,   46,   43,   40,   37,   34,   31,   28,   25,   22,   19,   16,   12,    9,    6,    3,
       0,   -3,   -6,   -9,  -12,  -16,  -19,  -22,  -25,  -28,  -31,  -34,  -37,  -40,  -43,  -46,
     -49,  -51,  -54,  -57,  -60,  -63,  -65,  -68,  -71,  -73,  -76,  -78,  -81,  -83,  -85,  -88,
     -90,  -92,  -94,  -96,  -98, -100, -102, -104, -106, -107, -109, -111, -112, -113, -115, -116,
    -117, -118, -120, -121, -122, -122, -123, -124, -125, -125, -126, -126, -126, -127, -127, -127,
    -127, -127, -127, -127, -126, -126, -126, -125, -125, -124, -123, -122, -122, -121, -120, -118,
    -117, -116, -115, -113, -112, -111, -109, -107, -106, -104, -102, -100,  -98,  -96,  -94,  -92,
     -90,  -88,  -85,  -83,  -81,  -78,  -76,  -73,  -71,  -68,  -65,  -63,  -60,  -57,  -54,  -51,
     -49,  -46,  -43,  -40,  -37,  -34,  -31,  -28,  -25,  -22,  -19,  -16,  -12,   -9,   -6,   -3,
};

// Colores sin el negro, para que todo el panel quede encendido
static const uint8_t paleta[8] = {
    COLOR_ROJO, COLOR_AMARILLO, COLOR_VERDE, COLOR_CIAN,
    COLOR_AZUL, COLOR_MAGENTA, COLOR_BLANCO, COLOR_CIAN
};

// Distancia al centro de cada píxel (se calcula una vez al arrancar)
static uint8_t distancia[64 * 64];

static uint32_t raiz(uint32_t n) {              // raíz entera, sin división
    uint32_t r = 0, b = 1u << 14;
    while (b > n) b >>= 2;
    while (b) {
        if (n >= r + b) { n -= r + b; r = (r >> 1) + b; }
        else            { r >>= 1; }
        b >>= 2;
    }
    return r;
}

static void preparar_distancias(void) {
    // dx*dx y dy*dy se llevan sumando impares: (d+1)^2 = d^2 + 2d + 1,
    // así no se llama a la multiplicación por software (el Quark no tiene MUL)
    int i = 0;
    uint32_t dy2 = 32 * 32;                     // (0 - 32)^2
    for (int dy = -32; dy < 32; dy++) {
        uint32_t dx2 = 32 * 32;
        for (int dx = -32; dx < 32; dx++) {
            distancia[i++] = (uint8_t)(raiz(dx2 + dy2) << 2);
            dx2 += (uint32_t)(2 * dx + 1);
        }
        dy2 += (uint32_t)(2 * dy + 1);
    }
}

// ------------------------------------------------------------- Escenas ---
static void plasma(uint32_t t) {
    for (int y = 0; y < 64; y++) {
        int sy = seno[((y << 2) + (y << 1) + t * 3) & 255] + seno[((y << 1) + y - (t << 1)) & 255];
        for (int x = 0; x < 64; x++) {
            int v = sy + seno[((x << 2) + x + (t << 1)) & 255] + seno[(((x + y) << 1) + x + y + t) & 255];
            pantalla_pixel(x, y, paleta[(v >> 5) & 7]);
        }
    }
}

static void arcoiris(uint32_t t) {
    for (int y = 0; y < 64; y++)
        for (int x = 0; x < 64; x++)
            pantalla_pixel(x, y, paleta[((x + y + (t << 1)) >> 3) & 7]);
}

static void anillos(uint32_t t) {
    const uint8_t *d = distancia;
    for (int y = 0; y < 64; y++)
        for (int x = 0; x < 64; x++)
            pantalla_pixel(x, y, paleta[((*d++ - (t << 2)) >> 4) & 7]);
}

static void color_solido(uint32_t t) {
    pantalla_limpiar(paleta[(t / 30) & 7]);     // cambia cada ~1 s
}

// ---------------------------------------------------------- Programa ---
#ifndef SIN_MAIN
int main(void) {
    preparar_distancias();
    pantalla_limpiar(COLOR_NEGRO);
    pantalla_brillo(BRILLO);
    pantalla_encender();
    imprimir("Video de prueba: plasma, arcoiris, anillos y color solido\r\n");

    uint32_t siguiente = HUB75_FRAME;
    uint32_t t = 0;
    while (1) {
        // Esperar al próximo cuadro del video (~30 por segundo)
        siguiente += CUADROS_PASO;
        while ((int32_t)(HUB75_FRAME - siguiente) < 0) { }

        switch ((t / DURACION) & 3) {
            case 0:  plasma(t);       break;
            case 1:  arcoiris(t);     break;
            case 2:  anillos(t);      break;
            default: color_solido(t); break;
        }
        t++;
    }
}
#endif
