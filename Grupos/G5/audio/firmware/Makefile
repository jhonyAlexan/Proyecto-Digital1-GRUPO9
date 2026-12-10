# Driver de audio (audio.h)
#   make prueba   compila y corre la prueba en el PC (gcc), sin la FPGA
#   make riscv    comprueba que audio.h y el ejemplo compilan para el femtoRV32
#   make clean    borra lo generado

CC      ?= gcc
RISCV   ?= riscv64-unknown-elf-gcc
CFLAGS  := -Wall -Wextra -O1

.PHONY: prueba riscv clean

prueba: prueba_pc
	./prueba_pc

prueba_pc: prueba_pc.c audio.h
	$(CC) $(CFLAGS) -o $@ prueba_pc.c

riscv: ejemplo_escala.c audio.h
	$(RISCV) $(CFLAGS) -march=rv32i -mabi=ilp32 -c -o ejemplo_escala.o ejemplo_escala.c

clean:
	rm -f prueba_pc ejemplo_escala.o
