#!/bin/sh
# Simula pruebas.hex (o el juego) en el procesador del curso (femtorv32_quark.v)
# con Icarus Verilog y modelos de los perifericos.
# Uso: sh correr.sh RUTA/femtorv32_quark.v          -> pruebas
#      sh correr.sh RUTA/femtorv32_quark.v juego    -> menu, tron y pelea (tarda unos minutos)
# Deja los cuadros guardados como .txt (un digito por pixel) y muestra los sonidos.
set -e
CPU=${1:?falta la ruta de femtorv32_quark.v}
FW=../../firmware
if [ "$2" = "juego" ]; then
  # el mismo codigo de la consola (menu, pelea y tron). Solo cambia la espera de
  # cada cuadro (100 000 ciclos en vez de 450 000) y las pausas del tron
  # (3, 2, 1 de 1,5 s a 0,3 s; entre rondas de 1,5 s a 0,5 s; volver al menu con 0,5 s),
  # para que no tarde tanto. La pausa queda mas larga que el tono del choque (0,35 s).
  # Las tramas de los mandos llegan cada 2 cuadros, como en la consola (30 por segundo).
  CC="riscv64-unknown-elf-gcc -march=rv32i -mabi=ilp32 -O2 -ffreestanding -fno-builtin -fno-pic -I$FW"
  riscv64-unknown-elf-gcc -march=rv32i -mabi=ilp32 -c $FW/crt0.S -o crt0.o
  OBJ=""
  for f in main menu juego tron controles pantalla hardware; do
    $CC -DFRECUENCIA_CPU=6000000 -DT_CONTEO=20 -DT_PAUSA=30 -DT_VOLVER=30 -c $FW/$f.c -o j_$f.o
    OBJ="$OBJ j_$f.o"
  done
  riscv64-unknown-elf-ld -m elf32lriscv --no-relax -T $FW/linker.ld crt0.o $OBJ -o juego.elf
  riscv64-unknown-elf-objcopy -O binary juego.elf juego.bin
  python3 $FW/tools/bin2hex.py juego.bin juego.hex 8192
  iverilog -g2012 -o sim -DHEX='"juego.hex"' -DFRAME_CYC=200000 -DTRAMA_NS=400000 \
    -DESCENARIO='"escenario_juego.vh"' tb_consola.v "$CPU"
else
  CC="riscv64-unknown-elf-gcc -march=rv32i -mabi=ilp32 -O2 -ffreestanding -fno-builtin -fno-pic -I$FW"
  # reloj y tiempos cortos para que la simulacion no tarde horas
  SIM="-DCPU_HZ=600000 -DCUADROS_POR_EFECTO=4 -DCUADROS_CAMBIO=6"
  riscv64-unknown-elf-gcc -march=rv32i -mabi=ilp32 -c $FW/crt0.S -o crt0.o
  $CC $SIM -c ../pruebas.c -o pruebas.o
  $CC -c $FW/controles.c -o controles.o
  riscv64-unknown-elf-ld -m elf32lriscv --no-relax -T $FW/linker.ld crt0.o pruebas.o controles.o -o sim.elf
  riscv64-unknown-elf-objcopy -O binary sim.elf sim.bin
  python3 $FW/tools/bin2hex.py sim.bin pruebas.hex 8192
  iverilog -g2012 -o sim tb_consola.v "$CPU"
fi
vvp -n sim
