// menu.c - al prender la consola sale este menu
//   joystick arriba/abajo  elegir PELEA o TRON
//   boton                  empezar (solo si los dos mandos estan conectados)
// Al terminar un juego (mantener el boton 2 s en la pantalla final) vuelve aqui.
#include "menu.h"
#include "controles.h"
#include "juego.h"
#include "pantalla.h"
#include "tron.h"

#define UMBRAL 40

juego_t juego;
tron_t tron;
menu_t menu;
static int modo = EN_MENU;

void iniciar_menu(menu_t *m) {
  m->elegido = 0;
  m->tiempo = 0;
  m->boton_antes = 1;  // si llega con el boton oprimido, primero hay que soltarlo
  m->eje_antes = 0;
}

int actualizar_menu(menu_t *m, int boton) {
  int son = 0;
  contar_cuadro();
  m->tiempo++;

  // sirve el joystick de cualquiera de los dos mandos
  int eje = 0;
  if (control[0].y > UMBRAL || control[1].y > UMBRAL) eje = 1;    // arriba
  if (control[0].y < -UMBRAL || control[1].y < -UMBRAL) eje = -1;  // abajo
  if (eje != 0 && eje != m->eje_antes) {
    int nueva = eje > 0 ? 0 : 1;
    if (nueva != m->opcion) son = SON_GOLPE;  // un clic al cambiar
    m->opcion = nueva;
  }
  m->eje_antes = eje;

  int b = control[0].boton || control[1].boton || boton;
  if (b && !m->boton_antes && conectado(0) && conectado(1)) {
    m->elegido = m->opcion + 1;
    son = SON_MENU;
  }
  m->boton_antes = b;
  return son;
}

static void marco(int x, int y, int w, int h, uint8_t color) {
  rect(x, y, w, 1, color);
  rect(x, y + h - 1, w, 1, color);
  rect(x, y, 1, h, color);
  rect(x + w - 1, y, 1, h, color);
}

void dibujar_menu(menu_t *m) {
  rect(0, 0, 64, 64, NEGRO);
  texto(22, 3, "ELIGE", AMARILLO);

  // la opcion elegida con marco blanco, la otra en azul
  marco(8, 12, 48, 13, m->opcion == 0 ? BLANCO : AZUL);
  texto(22, 16, "PELEA", m->opcion == 0 ? BLANCO : AZUL);
  rect(12, 16, 3, 5, AZUL);  // dos figuras: robot y caballero
  rect(49, 16, 3, 5, ROJO);

  marco(8, 28, 48, 13, m->opcion == 1 ? BLANCO : AZUL);
  texto(24, 32, "TRON", m->opcion == 1 ? BLANCO : AZUL);
  rect(11, 34, 6, 1, CIAN);  // dos estelas
  rect(47, 34, 6, 1, ROJO);

  // cuadrito verde si el mando esta conectado
  texto(14, 46, "J1", BLANCO);
  rect(23, 46, 5, 5, conectado(0) ? VERDE : ROJO);
  texto(36, 46, "J2", BLANCO);
  rect(45, 46, 5, 5, conectado(1) ? VERDE : ROJO);
  if ((m->tiempo >> 4) & 1) texto(22, 55, "PULSA", BLANCO);
}

// --- la consola: menu, pelea o tron ---

void iniciar_consola(void) {
  iniciar_controles();
  menu.opcion = 0;
  iniciar_menu(&menu);
  modo = EN_MENU;
}

int modo_consola(void) { return modo; }

int cuadro_consola(int boton) {
  int son = 0;

  if (modo == EN_MENU) {
    son = actualizar_menu(&menu, boton);
    if (menu.elegido == 1) {
      iniciar_juego(&juego);
      empezar_pelea(&juego);  // directo a pelear: los mandos ya se vieron en el menu
      modo = EN_PELEA;
    } else if (menu.elegido == 2) {
      iniciar_tron(&tron);
      modo = EN_TRON;
    }

  } else if (modo == EN_PELEA) {
    son = actualizar_juego(&juego, boton);
    // la pelea vuelve a su pantalla de inicio al mantener el boton en el final
    if (juego.estado == INICIO) {
      iniciar_menu(&menu);
      modo = EN_MENU;
    }

  } else {
    son = actualizar_tron(&tron, boton);
    if (tron.estado == T_SALIR) {
      iniciar_menu(&menu);
      modo = EN_MENU;
    }
  }

  if (modo == EN_MENU) dibujar_menu(&menu);
  else if (modo == EN_PELEA) dibujar(&juego);
  else dibujar_tron(&tron);
  return son;
}
