/**
 * @file audio.h
 * @brief Driver en C del periférico de audio del G5 para el femtoRV32.
 *
 * El periférico ocupa la región 0x0043 del mapa de memoria (sección 2.4 del README
 * de audio). Genera por sí solo una onda cuadrada y la envía por I2S al MAX98357A.
 *
 *   Dirección    Registro  Bits   Función
 *   0x00430000   FREQ      15:0   Incremento de fase: f = FREQ * fs / 65536
 *   0x00430004   VOL       6:0    Amplitud de la onda, de 0 a 127
 *   0x00430008   CONTROL   0      ENABLE: 1 = suena, 0 = silencio
 *
 * Cómo se usa desde el juego:
 *  - Ninguna función espera. El tono sigue sonando en el hardware hasta que otra
 *    llamada lo cambie o lo calle. La duración la decide el juego, por ejemplo
 *    contando cuadros, y no un ciclo de espera.
 *  - Un valor nuevo entra en la muestra siguiente (cada 21,3 us con 27 MHz).
 *    Escribir mientras suena es seguro: la fase no se reinicia y no hay saltos.
 *  - Las constantes NOTA_* y la macro AUDIO_FREQ_DE_HZ() suponen fs = 46 875 Hz,
 *    la que resulta del reloj de 27 MHz. Con otro reloj, defina AUDIO_FS_HZ antes
 *    de incluir este archivo y no use las constantes NOTA_*.
 *
 * Ejemplo (un efecto de golpe de 6 cuadros):
 * @code
 *   #include "audio.h"
 *
 *   static unsigned int cuadros_sonido = 0;
 *
 *   void efecto_golpe(void)            // al detectar el golpe
 *   {
 *       audio_tono(AUDIO_FREQ_DE_HZ(880), 48);
 *       cuadros_sonido = 6;
 *   }
 *
 *   void actualizar_audio(void)        // una vez por cuadro del juego
 *   {
 *       if (cuadros_sonido > 0 && --cuadros_sonido == 0)
 *           audio_silencio();
 *   }
 * @endcode
 */
#ifndef AUDIO_H
#define AUDIO_H

/* Dirección base. Se puede redefinir antes de incluir este archivo para probar el
 * driver en un PC, con los registros simulados en un arreglo. */
#ifndef AUDIO_BASE
#define AUDIO_BASE     0x00430000u
#endif

#define AUDIO_FREQ     (*(volatile unsigned int *) (AUDIO_BASE + 0x0))  /* paso de fase, 16 bits */
#define AUDIO_VOL      (*(volatile unsigned int *) (AUDIO_BASE + 0x4))  /* amplitud, 0 a 127 */
#define AUDIO_CONTROL  (*(volatile unsigned int *) (AUDIO_BASE + 0x8))  /* bit 0: ENABLE */

#define AUDIO_VOL_MAX   127u      /* VOL guarda 7 bits: 128 se guardaría como 0 y callaría el tono */
#define AUDIO_FREQ_MAX  0xFFFFu   /* FREQ guarda 16 bits */

/* Frecuencia de muestreo en Hz: reloj / 576. Con 27 MHz son 46 875 Hz. */
#ifndef AUDIO_FS_HZ
#define AUDIO_FS_HZ     46875u
#endif

/**
 * @brief Convierte una frecuencia en Hz al valor de FREQ, redondeado.
 *
 * FREQ = hz * 65536 / fs. Úsela solo con constantes: el compilador calcula el
 * resultado y no cuesta nada al ejecutar. Con un valor variable se haría una división
 * en tiempo de ejecución, que puede tardar muchos ciclos en el femtoRV32.
 * Por encima de fs/2 (23 437 Hz, FREQ = 32 768) el tono ya no suena como se espera.
 *
 * @param hz Frecuencia deseada en Hz, constante entera (con enteros el resultado puede
 *           diferir en 1 de la tabla NOTA_*, que usa las frecuencias con decimales).
 * @return Valor para AUDIO_FREQ o para el primer parámetro de audio_tono().
 */
#define AUDIO_FREQ_DE_HZ(hz)  ((unsigned int) (((hz) * 65536u + AUDIO_FS_HZ / 2u) / AUDIO_FS_HZ))

/* FREQ = f · 65536 / fs, redondeado, con fs = 46 875 Hz (reloj de 27 MHz). */
#define NOTA_DO4   366   /* 261,63 Hz -> 261,78 Hz */
#define NOTA_RE4   411   /* 293,66 Hz -> 293,97 Hz */
#define NOTA_MI4   461   /* 329,63 Hz -> 329,73 Hz */
#define NOTA_FA4   488   /* 349,23 Hz -> 349,04 Hz */
#define NOTA_SOL4  548   /* 392,00 Hz -> 391,96 Hz */
#define NOTA_LA4   615   /* 440,00 Hz -> 439,88 Hz */
#define NOTA_SI4   690   /* 493,88 Hz -> 493,53 Hz */
#define NOTA_DO5   732   /* 523,25 Hz -> 523,57 Hz */

/**
 * @brief Hace sonar una nota y vuelve de inmediato.
 *
 * Escribe FREQ y VOL y pone ENABLE en 1. El tono sigue sonando hasta que se llame a
 * audio_silencio() o a audio_tono() con otros valores.
 *
 * @param freq Valor de FREQ, de 1 a 65535. Use NOTA_* o AUDIO_FREQ_DE_HZ(). Con 0 y
 *             ENABLE = 1 la fase no avanza y la salida queda en un nivel fijo, que no
 *             es silencio; para callar use audio_silencio().
 * @param vol  Volumen, de 0 a 127. Si es mayor, se limita a 127. Con 0 la muestra
 *             vale 0 aunque ENABLE esté en 1.
 */
static inline void audio_tono(unsigned int freq, unsigned int vol)
{
    AUDIO_FREQ    = (freq > AUDIO_FREQ_MAX) ? AUDIO_FREQ_MAX : freq;
    AUDIO_VOL     = (vol  > AUDIO_VOL_MAX)  ? AUDIO_VOL_MAX  : vol;
    AUDIO_CONTROL = 1;
}

/**
 * @brief Cambia solo el volumen, sin tocar la frecuencia ni ENABLE.
 *
 * Sirve para subir o bajar el volumen de un tono que ya suena. Para apagar sin clic,
 * baje el volumen por pasos en cuadros sucesivos (por ejemplo 64, 32, 16, 0) y al
 * final llame a audio_silencio() (sección 2.2 del README de audio).
 *
 * @param vol Volumen, de 0 a 127. Si es mayor, se limita a 127.
 */
static inline void audio_volumen(unsigned int vol)
{
    AUDIO_VOL = (vol > AUDIO_VOL_MAX) ? AUDIO_VOL_MAX : vol;
}

/**
 * @brief Calla el audio y vuelve de inmediato.
 *
 * Pone ENABLE en 0: la muestra pasa a 0 de golpe, y si el tono sonaba fuerte puede
 * oírse un clic. BCLK y LRCLK siguen corriendo y DIN queda en 0. FREQ y VOL conservan
 * su valor.
 */
static inline void audio_silencio(void)
{
    AUDIO_CONTROL = 0;
}

#endif