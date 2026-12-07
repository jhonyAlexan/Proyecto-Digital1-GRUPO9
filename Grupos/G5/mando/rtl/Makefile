# Mando completo (joystick G5, IMU G3 y empaquetador G1): simulación y prueba en la Tang Nano 9K.
#   make                simula el mando con modelos de la ESP32-C3 y del BMI160: PASA o NO PASA
#   make wave           abre las formas de onda en GTKWave
#   make syn            sintetiza, ubica y empaqueta el mando del jugador 1: build/j1/tangnano9k.fs
#   make recursos       muestra los recursos usados y la frecuencia máxima
#   make config         carga el diseño en la tarjeta (se pierde al desconectarla)
#   make config-flash   lo guarda en la flash de la tarjeta: arranca solo, también con batería
#   make clean          borra lo generado
# Para el mando del jugador 2 se agrega JUGADOR=2 a syn, recursos, config y config-flash
# (por ejemplo: make config-flash JUGADOR=2). No hay que editar ningún archivo.
# El joystick se usa desde su carpeta (../../joystick/rtl), sin copiarlo.
JOY = ../../joystick/rtl
RTL = mando.v ventana_tramas.v imu_golpe.v \
      g3/spi_master.v g3/detector_golpe.v \
      g1/empaquetador.v g1/uart_8n1.v \
      $(JOY)/joystick_mando.v $(JOY)/joystick_solicitud.v $(JOY)/joystick_uart_tx.v \
      $(JOY)/joystick_uart_rx.v $(JOY)/joystick_rx_sync.v $(JOY)/joystick_ensamblador.v \
      $(JOY)/joystick_validador.v $(JOY)/joystick_registros_xy.v
TB  = tb_mando.v
IVERILOG = iverilog -g2012 -Wall -Wno-timescale
PLACA = placas/tangnano9k
JUGADOR ?= 1
ifeq ($(filter $(JUGADOR),1 2),)
$(error JUGADOR debe ser 1 o 2)
endif
B = build/j$(JUGADOR)

# Activa el entorno del curso si está instalado (igual que en el laboratorio FemtoRV)
ifneq ($(shell command -v digital-logic-design 2>/dev/null),)
RUN ?= source digital-logic-design activate >/dev/null &&
else
RUN ?=
endif
SHELL := /bin/bash

all: sim

tb_mando.vvp: $(RTL) $(TB)
	$(IVERILOG) -o $@ $(TB) $(RTL)

sim: tb_mando.vvp
	vvp -n tb_mando.vvp

wave: sim
	gtkwave tb_mando.vcd &

$(B)/tangnano9k.fs: $(RTL) $(PLACA)/top_mando_tangnano9k.v $(PLACA)/tangnano9k.cst
	mkdir -p $(B)
	$(RUN) yosys -q -p "chparam -set JUGADOR $(JUGADOR) top_mando_tangnano9k; synth_gowin -top top_mando_tangnano9k -json $(B)/tangnano9k.json" \
	  $(RTL) $(PLACA)/top_mando_tangnano9k.v -l $(B)/yosys.log
	@echo "Mando del jugador $(JUGADOR)" > $(B)/jugador.txt
	$(RUN) nextpnr-himbaechel --device GW1NR-LV9QN88PC6/I5 --vopt family=GW1N-9C \
	  --vopt cst=$(PLACA)/tangnano9k.cst --freq 27 \
	  --json $(B)/tangnano9k.json --write $(B)/tangnano9k_pnr.json -l $(B)/nextpnr.log 2> /dev/null \
	  || { echo "nextpnr falló: mira $(B)/nextpnr.log"; exit 1; }
	$(RUN) gowin_pack -d GW1N-9C -o $@ $(B)/tangnano9k_pnr.json

syn: $(B)/tangnano9k.fs

recursos: $(B)/tangnano9k.fs
	@grep -A 30 "Device utilisation" $(B)/nextpnr.log | grep -E "IOB|LUT4|ALU|DFF|BSRAM" | grep -v ": *0/"
	@grep "Max frequency" $(B)/nextpnr.log | tail -1

config: $(B)/tangnano9k.fs
	$(RUN) openFPGALoader -b tangnano9k $(B)/tangnano9k.fs

config-flash: $(B)/tangnano9k.fs
	$(RUN) openFPGALoader -b tangnano9k -f $(B)/tangnano9k.fs

clean:
	rm -rf tb_mando.vvp tb_mando.vcd build

.PHONY: all sim wave syn recursos config config-flash clean

.PHONY: all sim wave syn recursos config clean
