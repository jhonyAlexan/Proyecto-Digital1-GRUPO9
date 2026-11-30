/* ejemplo_escala.c: toca la escala de Do4 a Do5 y hace una pausa, una y otra vez.
 * Usa solo el driver audio.h. La espera es un ciclo vacío: su duración depende del
 * reloj y de cuántos ciclos tarde el femtoRV32 en cada vuelta, así que ESPERA_NOTA
 * se ajusta midiendo con un cronómetro.
 */
#include "audio.h"

#define VOLUMEN      32          /* volumen bajo: la placa se alimenta por USB */
#define ESPERA_NOTA  1000000u    /* vueltas del ciclo de espera (ajustar) */

static void esperar(unsigned int vueltas)
{
    volatile unsigned int i;
    for (i = 0; i < vueltas; i++) {
        /* nada: solo gasta tiempo */
    }
}

int main(void)
{
    const unsigned int escala[8] = {
        NOTA_DO4, NOTA_RE4, NOTA_MI4, NOTA_FA4, NOTA_SOL4, NOTA_LA4, NOTA_SI4, NOTA_DO5
    };
    int n;

    while (1) {
        for (n = 0; n < 8; n++) {
            audio_tono(escala[n], VOLUMEN);
            esperar(ESPERA_NOTA);
        }
        audio_silencio();
        esperar(ESPERA_NOTA);
    }
    return 0;
}
