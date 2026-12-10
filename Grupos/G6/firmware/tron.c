// tron.c - motos de luz para dos jugadores
// La arena es la pantalla de 64x64 sin las 7 filas de arriba (marcador).
// Las estelas se guardan en mapa[]: 0 = libre, otro valor = color de la estela.
// Asi chocar es solo mirar si el pixel de adelante no es 0.
//
// Entradas de cada mando:
//   joystick   girar (no se puede devolver)
//   boton      turbo: avanza el doble de rapido un rato (3 por ronda)
//   golpe      sacudir el mando (la IMU) tambien prende el turbo
// Solo sumas, restas y desplazamientos (la CPU no tiene multiplicacion).
#include "tron.h"
#include "controles.h"
#include "juego.h"
#include "pantalla.h"

#define ARRIBA_ARENA 7    // fila de la pared de arriba (encima va el marcador)
#define PASO        2     // avanza 1 pixel cada 2 cuadros (30 px/s)
#define T_TURBO     45    // 0,75 s avanzando cada cuadro
#define TURBOS      3
#define RONDAS_GANAR 3
// la simulacion acorta estos tiempos para no tardar tanto (ver pruebas/simulacion/correr.sh)
#ifndef T_CONTEO
#define T_CONTEO    90    // 1,5 s de 3, 2, 1
#endif
#ifndef T_PAUSA
#define T_PAUSA     90    // 1,5 s mostrando quien gano la ronda
#endif
#ifndef T_VOLVER
#define T_VOLVER    120   // mantener el boton 2 s en el final
#endif
#define UMBRAL      40

#define PARED AMARILLO

static uint8_t mapa[64 * 64] __attribute__((aligned(4)));

// cuanto se mueve en x y en y con cada direccion
static const int8_t dx[4] = {1, 0, -1, 0};
static const int8_t dy[4] = {0, 1, 0, -1};

static int celda(int x, int y) { return (y << 6) + x; }  // y*64 + x

static void iniciar_moto(moto_t *m, int x, int dir, uint8_t color) {
  m->x = x;
  m->y = 35;  // mitad de la arena
  m->dir = dir;
  m->quiere = dir;
  m->espera = PASO;
  m->turbo = 0;
  m->turbos = TURBOS;
  m->pide_antes = 1;  // si viene con el boton oprimido no gasta turbo
  m->choco = 0;
  m->color = color;
}

// limpia la arena, pinta las paredes y pone las motos en su sitio
static void empezar_ronda(tron_t *t) {
  for (int i = 0; i < 64 * 64; i++) mapa[i] = 0;
  for (int x = 0; x < 64; x++) {
    mapa[celda(x, ARRIBA_ARENA)] = PARED;
    mapa[celda(x, 63)] = PARED;
  }
  for (int y = ARRIBA_ARENA; y < 64; y++) {
    mapa[celda(0, y)] = PARED;
    mapa[celda(63, y)] = PARED;
  }
  iniciar_moto(&t->m[0], 12, 0, CIAN);  // J1 a la izquierda mirando a la derecha
  iniciar_moto(&t->m[1], 51, 2, ROJO);  // J2 a la derecha mirando a la izquierda
  mapa[celda(12, 35)] = CIAN;
  mapa[celda(51, 35)] = ROJO;
  t->ronda++;
  t->estado = T_CUENTA;
  t->tiempo = 0;
}

static void empezar_partida(tron_t *t) {
  t->m[0].puntos = 0;
  t->m[1].puntos = 0;
  t->ronda = 0;
  t->ganador = 0;
  empezar_ronda(t);
}

void iniciar_tron(tron_t *t) {
  t->boton_antes = 1;
  t->sostenido = 0;
  empezar_partida(t);
}

// direccion que marca el joystick (-1 = suelto)
static int direccion(control_t *c) {
  int ax = c->x < 0 ? -c->x : c->x;
  int ay = c->y < 0 ? -c->y : c->y;
  if (ax < UMBRAL && ay < UMBRAL) return -1;
  if (ax > ay) return c->x > 0 ? 0 : 2;
  return c->y > 0 ? 3 : 1;  // y positivo = arriba, y en la pantalla crece hacia abajo
}

// lee el mando: giro pedido y turbo. Devuelve 1 si prendio el turbo.
static int leer_moto(moto_t *m, control_t *c) {
  int d = direccion(c);
  if (d >= 0 && d != ((m->dir + 2) & 3)) m->quiere = d;  // no se puede devolver

  // el turbo se pide con el boton o sacudiendo el mando (bit golpe de la IMU).
  // Solo cuenta el momento en que empieza: el golpe dura 150 ms en 1 y el boton
  // puede quedarse oprimido, y ninguno de los dos debe gastar mas de un turbo.
  int pide = c->boton || c->ataque;
  int prende = 0;
  if (pide && !m->pide_antes && m->turbos > 0 && m->turbo == 0) {
    m->turbos--;
    m->turbo = T_TURBO;
    prende = 1;
  }
  m->pide_antes = pide;
  return prende;
}

// un cuadro de carrera. Devuelve 1 si alguien choco.
static int correr(tron_t *t) {
  int mueve[2], nx[2], ny[2];

  // quien avanza en este cuadro
  for (int j = 0; j < 2; j++) {
    moto_t *m = &t->m[j];
    mueve[j] = 0;
    m->espera--;
    if (m->espera <= 0) {
      mueve[j] = 1;
      m->espera = m->turbo > 0 ? 1 : PASO;
      m->dir = m->quiere;
      nx[j] = m->x + dx[m->dir];
      ny[j] = m->y + dy[m->dir];
    }
    if (m->turbo > 0) m->turbo--;
  }

  // primero se revisan los dos choques y despues se mueve: nadie tiene ventaja
  for (int j = 0; j < 2; j++)
    if (mueve[j] && mapa[celda(nx[j], ny[j])] != 0) t->m[j].choco = 1;
  if (mueve[0] && mueve[1] && nx[0] == nx[1] && ny[0] == ny[1]) {
    t->m[0].choco = 1;  // de frente al mismo pixel: chocan los dos
    t->m[1].choco = 1;
  }

  for (int j = 0; j < 2; j++) {
    moto_t *m = &t->m[j];
    if (mueve[j] && !m->choco) {
      m->x = nx[j];
      m->y = ny[j];
      mapa[celda(m->x, m->y)] = m->color;  // la estela
    }
  }
  return t->m[0].choco || t->m[1].choco;
}

int actualizar_tron(tron_t *t, int boton) {
  int son = 0;
  contar_cuadro();
  t->tiempo++;

  int b = control[0].boton || control[1].boton || boton;
  moto_t *m1 = &t->m[0], *m2 = &t->m[1];

  if (t->estado == T_CUENTA) {
    // el turbo cuenta desde que suelten el boton (o termine el golpe) durante el 3, 2, 1
    m1->pide_antes = control[0].boton || control[0].ataque;
    m2->pide_antes = control[1].boton || control[1].ataque;
    if (t->tiempo >= T_CONTEO) {
      t->estado = T_CORRER;
      t->tiempo = 0;
      son = SON_MENU;
    }

  } else if (t->estado == T_CORRER) {
    if (leer_moto(m1, &control[0])) son = SON_GOLPE;
    if (leer_moto(m2, &control[1])) son = SON_GOLPE;
    if (correr(t)) {
      // gana la ronda el que no choco (si chocan los dos, nadie)
      if (!m1->choco) m1->puntos++;
      if (!m2->choco) m2->puntos++;
      t->estado = T_CHOQUE;
      t->tiempo = 0;
      son = SON_CAIDA;
    }

  } else if (t->estado == T_CHOQUE) {
    if (t->tiempo >= T_PAUSA) {
      // en cada ronda suma maximo uno, asi que no pueden llegar los dos a la vez
      if (m1->puntos >= RONDAS_GANAR || m2->puntos >= RONDAS_GANAR) {
        t->ganador = m1->puntos > m2->puntos ? 1 : 2;
        t->estado = T_FIN;
        t->tiempo = 0;
        t->sostenido = -1;  // espera a que suelten el boton
        son = SON_FIN;
      } else {
        empezar_ronda(t);
      }
    }

  } else if (t->estado == T_FIN) {
    // pulsar = revancha; mantener 2 s = volver al menu (igual que en la pelea)
    if (b) {
      if (t->sostenido >= 0) {
        t->sostenido++;
        if (t->sostenido >= T_VOLVER) {
          t->estado = T_SALIR;
          son = SON_MENU;
        }
      }
    } else {
      if (t->sostenido > 0 && t->tiempo > 60) {
        empezar_partida(t);
        son = SON_MENU;
      }
      t->sostenido = 0;
    }
  }
  t->boton_antes = b;
  return son;
}

// --- dibujo ---

static void numero(int x, int y, int n, uint8_t color) {
  char s[2] = {(char)('0' + n), 0};
  texto(x, y, s, color);
}

static void marcador(tron_t *t) {
  texto(1, 1, "J1", CIAN);
  numero(10, 1, t->m[0].puntos, BLANCO);
  for (int i = 0; i < t->m[0].turbos; i++) rect(16 + i + i + i, 3, 2, 2, CIAN);
  texto(55, 1, "J2", ROJO);
  numero(50, 1, t->m[1].puntos, BLANCO);
  for (int i = 0; i < t->m[1].turbos; i++) rect(46 - i - i - i, 3, 2, 2, ROJO);
}

void dibujar_tron(tron_t *t) {
  // copia la arena a la pantalla de 4 en 4 bytes
  uint32_t *de = (uint32_t *)mapa;
  uint32_t *a = (uint32_t *)pantalla;
  for (int i = 0; i < 1024; i++) a[i] = de[i];
  rect(0, 0, 64, ARRIBA_ARENA, NEGRO);
  marcador(t);

  // cabezas en blanco; la que choco parpadea
  for (int j = 0; j < 2; j++) {
    moto_t *m = &t->m[j];
    if (!m->choco || ((t->tiempo >> 3) & 1))
      pantalla[celda(m->x, m->y)] = m->turbo > 0 ? AMARILLO : BLANCO;
  }

  if (t->estado == T_CUENTA) {
    int n = 3;  // 3, 2, 1: cada numero dura medio segundo
    if (t->tiempo >= T_CONTEO - 60) n = 2;
    if (t->tiempo >= T_CONTEO - 30) n = 1;
    rect(16, 22, 32, 17, NEGRO);
    texto(18, 24, "RONDA", AMARILLO);
    if (t->ronda <= 9) numero(42, 24, t->ronda, AMARILLO);
    numero(30, 31, n, BLANCO);  // 3, 2, 1

  } else if (t->estado == T_CHOQUE) {
    // arriba de la fila de salida, para que se vea donde chocaron
    rect(14, 17, 36, 9, NEGRO);
    if (t->m[0].choco && t->m[1].choco) texto(21, 19, "EMPATE", BLANCO);
    else if (t->m[1].choco) texto(16, 19, "PUNTO J1", CIAN);
    else texto(16, 19, "PUNTO J2", ROJO);

  } else if (t->estado == T_FIN || t->estado == T_SALIR) {
    rect(12, 20, 40, 20, NEGRO);
    texto(18, 23, "GANA", AMARILLO);
    if (t->ganador == 1) texto(38, 23, "J1", CIAN);
    else texto(38, 23, "J2", ROJO);
    if ((t->tiempo >> 4) & 1) texto(16, 31, "REVANCHA", BLANCO);
    // barra mientras mantiene el boton: llena = volver al menu
    if (t->sostenido > 0) rect(2, 60, t->sostenido >> 1, 2, AMARILLO);
  }
}
