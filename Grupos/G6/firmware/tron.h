// tron.h - segundo juego: motos de luz (Tron)
// Cada moto deja una estela. Pierde la ronda la que choque con una pared o
// con cualquier estela. Gana la partida el primero que llegue a 3 rondas.
#ifndef TRON_H
#define TRON_H

#include <stdint.h>

// estados del Tron
#define T_CUENTA 0  // 3, 2, 1 antes de cada ronda
#define T_CORRER 1
#define T_CHOQUE 2  // alguien choco: se muestra quien gano la ronda
#define T_FIN    3  // alguien llego a 3 rondas
#define T_SALIR  4  // mantuvo el boton en el final: volver al menu

typedef struct {
  int x, y;        // cabeza de la moto, en pixeles
  int dir;         // 0 derecha, 1 abajo, 2 izquierda, 3 arriba
  int quiere;      // direccion pedida con el joystick (se aplica al avanzar)
  int espera;      // cuadros que faltan para avanzar un pixel
  int turbo;       // cuadros de turbo que le quedan
  int turbos;      // turbos que le quedan en la ronda
  int pide_antes;  // boton o golpe en el cuadro anterior (para pedir turbo una vez)
  int choco;
  int puntos;      // rondas ganadas
  uint8_t color;
} moto_t;

typedef struct {
  int estado;
  int tiempo;      // cuadros en el estado actual
  int ronda;
  int ganador;     // 1 o 2 al final (0 = empate en la ronda)
  int boton_antes;
  int sostenido;   // cuadros con el boton oprimido en la pantalla final
  moto_t m[2];
} tron_t;

void iniciar_tron(tron_t *t);
int actualizar_tron(tron_t *t, int boton);  // devuelve el sonido
void dibujar_tron(tron_t *t);

#endif
