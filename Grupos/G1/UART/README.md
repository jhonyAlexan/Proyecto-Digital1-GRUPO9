# G1 · UART (historial)

Esta carpeta guarda las primeras versiones de la comunicación de los mandos del G1. **Ya no son las que se usan.** El periférico actual (trama de 8 bytes, región `0x0047`) está en [`../mandos/`](../mandos/README.md).

| Carpeta | Qué es |
|---|---|
| [`Propuesta/`](Propuesta/README.md) | Código de Cesar Jaramillo: `uart_8n1`, `empaquetador` y `desempaquetador` con pares dirección/valor. De aquí salen el receptor y el desempaquetador que usa `mandos/`, adaptados a la trama de 8 bytes. |
| `V1/` | Primera prueba de UART de 8 bits (transmisor, receptor y prueba de lazo). |

La antigua carpeta `V2/` (respaldo de la trama de 4 bytes y copias de trabajo) se retiró porque todo su código útil quedó en `mandos/`. Se puede consultar en el historial de git.
