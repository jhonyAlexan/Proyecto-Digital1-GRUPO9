// main.c - consola del grupo negro: menu con dos juegos (pelea y tron)
#include "hardware.h"
#include "menu.h"
#include "pantalla.h"

#define CICLOS_POR_CUADRO (FRECUENCIA_CPU / 60)  // 60 cuadros por segundo

int main(void) {
  iniciar_hardware();
  iniciar_consola();  // empieza en el menu

  while (1) {
    uint32_t inicio = ciclos();

    leer_mandos();
    int son = cuadro_consola(boton_inicio());  // menu, pelea o tron: mueve y dibuja
    sonido(son);
    enviar_pantalla(pantalla);

    // esperar a que se cumpla 1/60 s (16,7 ms) desde el inicio del cuadro
    while (ciclos() - inicio < CICLOS_POR_CUADRO) {
    }
  }
  return 0;
}
