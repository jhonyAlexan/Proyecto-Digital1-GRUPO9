// hardware_web.c - reemplaza hardware.c para probar en el navegador
// Corre el mismo codigo de la consola: menu, pelea y tron.
#include "../firmware/controles.h"
#include "../firmware/hardware.h"
#include "../firmware/juego.h"
#include "../firmware/menu.h"
#include "../firmware/pantalla.h"
#include "../firmware/tron.h"

#define EXPORTAR(n) __attribute__((export_name(n)))

extern juego_t juego;  // estan en menu.c
extern tron_t tron;

// clang convierte el borrado de la pantalla en memset y la copia del Tron en
// memcpy; en el navegador no hay libc
void *memset(void *d, int c, unsigned long n) {
  unsigned char *p = d;
  while (n--) *p++ = (unsigned char)c;
  return d;
}

void *memcpy(void *d, const void *s, unsigned long n) {
  unsigned char *p = d;
  const unsigned char *q = s;
  while (n--) *p++ = *q++;
  return d;
}

void leer_mandos(void) {}
void enviar_pantalla(uint8_t *p) {}
void sonido(int efecto) {}
uint32_t ciclos(void) { return 0; }
int boton_inicio(void) { return 0; }
void iniciar_hardware(void) {}

EXPORTAR("iniciar") void iniciar(void) { iniciar_consola(); }

EXPORTAR("byte") void byte(uint8_t b) { recibir_byte(b); }

// un cuadro: lo mismo que hace main.c en la consola
EXPORTAR("cuadro") int cuadro(int boton) { return cuadro_consola(boton); }

EXPORTAR("leds") uint8_t *leds(void) { return pantalla; }

// 0 = menu, 1 = pelea, 2 = tron
EXPORTAR("modo") int modo(void) { return modo_consola(); }

// estado del juego que se esta jugando (ver juego.h y tron.h)
EXPORTAR("estado") int estado(void) {
  if (modo_consola() == EN_TRON) return tron.estado;
  return juego.estado;
}
