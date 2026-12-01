/* mandos.h: driver del periférico de mandos (G1) para el femtoRV32.
 * Región 0x0047. Mismo mapa que usa el G6 en firmware/hardware.h (MANDOS_BASE, MANDO_J1, ...).
 * Los registros son de solo lectura: el periférico se actualiza solo con cada trama válida. */
#ifndef MANDOS_H
#define MANDOS_H

#include <stdint.h>

#define MANDOS_JOY1    (*(volatile uint32_t *) 0x00470000)
#define MANDOS_JOY2    (*(volatile uint32_t *) 0x00470004)
#define MANDOS_STATUS  (*(volatile uint32_t *) 0x00470008)

#define MANDOS_P1_VALID        (1u << 0)
#define MANDOS_P2_VALID        (1u << 1)
#define MANDOS_UART_ERROR      (1u << 2)
#define MANDOS_CHECKSUM_ERROR  (1u << 3)

typedef struct {
    int8_t  x;        /* -127 a 127, derecha positivo */
    int8_t  y;        /* -127 a 127, arriba positivo  */
    uint8_t shield;   /* botón del joystick           */
    uint8_t punch;    /* golpe (IMU del G3)           */
    uint8_t seq;      /* sube en cada trama           */
} mando_t;

/* Una sola lectura de 32 bits: los cinco campos son de la misma trama. */
static inline mando_t mandos_decodificar(uint32_t r)
{
    mando_t m;
    m.x      = (int8_t)(r & 0xFF);
    m.y      = (int8_t)((r >> 8) & 0xFF);
    m.shield = (r >> 16) & 1;
    m.punch  = (r >> 17) & 1;
    m.seq    = (r >> 24) & 0xFF;
    return m;
}

static inline mando_t mandos_leer(int jugador)   /* jugador 1 o 2 */
{
    return mandos_decodificar(jugador == 2 ? MANDOS_JOY2 : MANDOS_JOY1);
}

/* 1 si ya llegó al menos una trama válida de ese jugador desde el reset. */
static inline int mandos_conectado(int jugador)
{
    return (MANDOS_STATUS & (jugador == 2 ? MANDOS_P2_VALID : MANDOS_P1_VALID)) != 0;
}

#endif
