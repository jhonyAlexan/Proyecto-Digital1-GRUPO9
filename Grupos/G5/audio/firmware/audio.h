/* audio.h: driver del periférico de audio del G5 para el femtoRV32.
 * El periférico ocupa la región 0x0043 del mapa de memoria y tiene tres registros
 * (sección 2.4 del README de audio). Basta con escribirlos: el hardware genera el
 * tono solo, sin que el procesador tenga que esperar nada.
 */
#ifndef AUDIO_H
#define AUDIO_H

#define AUDIO_BASE     0x00430000u
#define AUDIO_FREQ     (*(volatile unsigned int *) (AUDIO_BASE + 0x0))  /* paso de fase, 16 bits */
#define AUDIO_VOL      (*(volatile unsigned int *) (AUDIO_BASE + 0x4))  /* amplitud, 0 a 127 */
#define AUDIO_CONTROL  (*(volatile unsigned int *) (AUDIO_BASE + 0x8))  /* bit 0: ENABLE */

/* FREQ = f · 65536 / fs, redondeado, con fs = 46 875 Hz (reloj de 27 MHz). */
#define NOTA_DO4   366   /* 261,63 Hz -> 261,78 Hz */
#define NOTA_RE4   411   /* 293,66 Hz -> 293,97 Hz */
#define NOTA_MI4   461   /* 329,63 Hz -> 329,73 Hz */
#define NOTA_FA4   488   /* 349,23 Hz -> 349,04 Hz */
#define NOTA_SOL4  548   /* 392,00 Hz -> 391,96 Hz */
#define NOTA_LA4   615   /* 440,00 Hz -> 439,88 Hz */
#define NOTA_SI4   690   /* 493,88 Hz -> 493,53 Hz */
#define NOTA_DO5   732   /* 523,25 Hz -> 523,57 Hz */

/* Suena la nota freq con volumen vol (0 a 127). */
static inline void audio_tono(unsigned int freq, unsigned int vol)
{
    AUDIO_FREQ    = freq;
    AUDIO_VOL     = vol;
    AUDIO_CONTROL = 1;
}

/* Silencio: DIN queda en 0, pero BCLK y LRCLK siguen corriendo. */
static inline void audio_silencio(void)
{
    AUDIO_CONTROL = 0;
}

#endif
