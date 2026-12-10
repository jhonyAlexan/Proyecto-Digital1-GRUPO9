// menu.h - menu para elegir el juego y el cuadro de la consola
#ifndef MENU_H
#define MENU_H

// en que parte esta la consola
#define EN_MENU  0
#define EN_PELEA 1
#define EN_TRON  2

typedef struct {
  int opcion;       // 0 = pelea, 1 = tron
  int elegido;      // 0 = todavia nada, 1 = pelea, 2 = tron
  int tiempo;
  int boton_antes;
  int eje_antes;    // para mover la opcion una vez por empujon
} menu_t;

void iniciar_menu(menu_t *m);
int actualizar_menu(menu_t *m, int boton);  // devuelve el sonido
void dibujar_menu(menu_t *m);

// todo lo de un cuadro (menu, pelea o tron): lo usan main.c y la beta web
void iniciar_consola(void);
int cuadro_consola(int boton);  // devuelve el sonido
int modo_consola(void);         // EN_MENU, EN_PELEA o EN_TRON

#endif
