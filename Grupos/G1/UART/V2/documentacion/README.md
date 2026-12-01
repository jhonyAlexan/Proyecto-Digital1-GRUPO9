
# V2 · documentación (archivos de apoyo)

Aquí quedan los archivos de apoyo de la documentación de V2. La documentación completa del periférico, con el marco teórico y las etapas de diseño en orden, está en [`Grupos/G1/mandos/`](../../../mandos/README.md).

| Carpeta | Qué tiene |
| --- | --- |
| `rtl/` | Copia de referencia del RTL para la trama de 8 bytes: `uart_8n1.v`, `desempaquetador.v` y `perip_mandos.v` |
| `sim/` | Banco de prueba por el bus del SoC (`tb_perip_mandos_filas.v`), prueba de tiempos con el procesador (`tb_soc_mandos_tiempos.v`), mutantes y la configuración de GTKWave |
| `anterior_trama_4bytes/` | La primera versión del G1, con la trama de 4 bytes. Se deja como historial, ya no es la que se usa |

## Cómo correr las pruebas

Desde `sim/`, con Icarus Verilog:

```bash
make filas      # banco del periférico a 27 MHz, revisa que se recorran todas las filas del ASMD
make mutantes   # mete 5 fallas a propósito; el banco tiene que detectar las 5
make wave       # abre GTKWave
```

`make soc` necesita la copia de la consola que arma `make soc` desde la carpeta `V2/`.

El reloj que se usa es 27 MHz, el de la Tang Nano 9K. Último resultado: 23 de 23 comprobaciones bien y 5 de 5 mutantes detectados.
