/* prueba_pc.c: prueba del driver audio.h en el PC, sin la FPGA.
 *
 * Los tres registros del periférico se reemplazan por un arreglo. Antes de incluir
 * audio.h se redefine AUDIO_BASE con la dirección de ese arreglo, así que el driver
 * escribe en memoria del PC en vez de en 0x0043_0000.
 *
 * El arreglo guarda lo que escribe el driver (32 bits). Para comprobar los casos de
 * borde de la sección 2.4 del README, la función registro_hw() recorta cada valor
 * como lo hace audio_regs.v: FREQ guarda 16 bits, VOL 7 bits y CONTROL 1 bit.
 *
 * Compilar y correr:  make prueba   (o: gcc -Wall -Wextra -o prueba_pc prueba_pc.c)
 * Termina con PASA o FALLA y el código de salida 0 o 1.
 */
#include <stdio.h>

static volatile unsigned int regs_sim[3];   /* [0] FREQ, [1] VOL, [2] CONTROL */

#define AUDIO_BASE ((unsigned long) regs_sim)
#include "audio.h"

static int fallas = 0;
static int pruebas = 0;

static void comprobar(const char *caso, unsigned int obtenido, unsigned int esperado)
{
    pruebas++;
    if (obtenido != esperado) {
        fallas++;
        printf("FALLA  %-45s obtenido %u, esperado %u\n", caso, obtenido, esperado);
    } else {
        printf("ok     %-45s %u\n", caso, obtenido);
    }
}

/* Valor que quedaría en el registro del hardware (audio_regs.v). */
static unsigned int registro_hw(int i)
{
    static const unsigned int mascara[3] = { 0xFFFFu, 0x7Fu, 0x1u };
    return regs_sim[i] & mascara[i];
}

static void borrar_registros(void)
{
    regs_sim[0] = 0xDEAD;   /* valores basura: si el driver no escribe, se nota */
    regs_sim[1] = 0xDEAD;
    regs_sim[2] = 0xDEAD;
}

int main(void)
{
    /* 1. Direcciones: cada registro a 4 bytes del anterior, como en la sección 2.4. */
    comprobar("FREQ en base + 0",    (unsigned int) ((unsigned long) &AUDIO_FREQ    - AUDIO_BASE), 0);
    comprobar("VOL en base + 4",     (unsigned int) ((unsigned long) &AUDIO_VOL     - AUDIO_BASE), 4);
    comprobar("CONTROL en base + 8", (unsigned int) ((unsigned long) &AUDIO_CONTROL - AUDIO_BASE), 8);

    /* 2. Tabla de notas: La4 = 440 Hz con fs = 46 875 Hz (criterio de 2.5). */
    comprobar("NOTA_LA4", NOTA_LA4, 615);
    comprobar("AUDIO_FREQ_DE_HZ(440)", AUDIO_FREQ_DE_HZ(440), 615);
    comprobar("AUDIO_FREQ_DE_HZ(880)", AUDIO_FREQ_DE_HZ(880), 1230);   /* tono del juego */

    /* 3. audio_tono() escribe los tres registros. */
    borrar_registros();
    audio_tono(NOTA_LA4, 64);
    comprobar("audio_tono: FREQ", registro_hw(0), 615);
    comprobar("audio_tono: VOL", registro_hw(1), 64);
    comprobar("audio_tono: ENABLE", registro_hw(2), 1);

    /* 4. Caso de borde: VOL = 128. Sin el límite, el hardware guardaría 0 y callaría
     *    el tono; el driver lo deja en 127. */
    audio_tono(NOTA_LA4, 128);
    comprobar("VOL = 128 se limita a 127", registro_hw(1), 127);
    comprobar("VOL = 128 sin límite daría 0 (hardware)", 128u & 0x7Fu, 0);

    /* 5. Caso de borde: FREQ por encima de 16 bits se limita a 65 535. */
    audio_tono(70000u, 32);
    comprobar("FREQ = 70000 se limita a 65535", registro_hw(0), 65535);

    /* 6. audio_volumen() cambia solo VOL. */
    audio_tono(NOTA_DO5, 64);
    audio_volumen(16);
    comprobar("audio_volumen: VOL", registro_hw(1), 16);
    comprobar("audio_volumen: FREQ no cambia", registro_hw(0), NOTA_DO5);
    comprobar("audio_volumen: ENABLE no cambia", registro_hw(2), 1);
    audio_volumen(200);
    comprobar("audio_volumen(200) se limita a 127", registro_hw(1), 127);

    /* 7. audio_silencio() pone ENABLE en 0 y conserva FREQ y VOL. */
    audio_silencio();
    comprobar("audio_silencio: ENABLE", registro_hw(2), 0);
    comprobar("audio_silencio: FREQ se conserva", registro_hw(0), NOTA_DO5);
    comprobar("audio_silencio: VOL se conserva", registro_hw(1), 127);

    /* 8. Bajada de volumen sin clic, como en el juego del G6: 64, 32, 16, 0. */
    {
        static const unsigned int pasos[4] = { 64, 32, 16, 0 };
        int i;
        audio_tono(AUDIO_FREQ_DE_HZ(880), pasos[0]);
        for (i = 1; i < 4; i++) {
            audio_volumen(pasos[i]);
            comprobar("bajada de volumen: paso", registro_hw(1), pasos[i]);
        }
        audio_silencio();
        comprobar("bajada de volumen: ENABLE al final", registro_hw(2), 0);
    }

    printf("\n%d pruebas, %d fallas: %s\n", pruebas, fallas, fallas ? "FALLA" : "PASA");
    return fallas ? 1 : 0;
}
