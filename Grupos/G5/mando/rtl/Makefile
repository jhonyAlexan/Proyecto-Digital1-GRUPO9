# Mando completo (joystick G5, IMU G3 y empaquetador G1): simulación y prueba en la Tang Nano 9K.
#   make                simula el mando con modelos de la ESP32-C3 y del BMI160: PASA o NO PASA
#   make wave           abre las formas de onda en GTKWave
#   make syn            sintetiza, ubica y empaqueta el mando del jugador 1 para la PCB v1:
#                       build/pcb/j1/mando.fs
#   make recursos       muestra los recursos usados y la frecuencia máxima
#   make config         carga el diseño en la tarjeta (se pierde al desconectarla)
#   make config-flash   lo guarda en la flash de la tarjeta: arranca solo, también con batería
#   make clean          borra lo generado
# Para el mando del jugador 2 se agrega JUGADOR=2 (por ejemplo: make config-flash JUGADOR=2).
# Para el montaje en protoboard se agrega PLACA=protoboard. Por defecto la placa es la PCB v1.
# Opciones de la prueba del 15 de diciembre (README, sección 8.5):
#   INVERTIR=1  la trama lleva -X y -Y (palanca montada al revés): build/pcb/j1_inv/mando.fs
#   CLICK=0     se ignora el click de la palanca; el escudo queda en el botón B
# Las dos sirven también con make (la simulación revisa el resultado con esa opción).
# No hay que editar ningún archivo.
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

JUGADOR ?= 1
ifeq ($(filter $(JUGADOR),1 2),)
$(error JUGADOR debe ser 1 o 2)
endif

INVERTIR ?= 0
ifeq ($(filter $(INVERTIR),0 1),)
$(error INVERTIR debe ser 0 o 1)
endif
CLICK ?= 1
ifeq ($(filter $(CLICK),0 1),)
$(error CLICK debe ser 0 o 1)
endif
OPCIONES = $(if $(filter 1,$(INVERTIR)),_inv)$(if $(filter 0,$(CLICK)),_sinclick)

PLACA ?= pcb
ifeq ($(PLACA),pcb)
DIR_PLACA = placas/pcb_v1
TOP       = top_mando_pcb
CST       = $(DIR_PLACA)/pcb_v1.cst
RTL_PLACA = $(DIR_PLACA)/top_mando_pcb.v $(DIR_PLACA)/antirrebote.v
else ifeq ($(PLACA),protoboard)
DIR_PLACA = placas/tangnano9k
TOP       = top_mando_tangnano9k
CST       = $(DIR_PLACA)/tangnano9k.cst
RTL_PLACA = $(DIR_PLACA)/top_mando_tangnano9k.v
else
$(error PLACA debe ser pcb o protoboard)
endif

B = build/$(PLACA)/j$(JUGADOR)$(OPCIONES)

# Activa el entorno del curso si está instalado (igual que en el laboratorio FemtoRV)
ifneq ($(shell command -v digital-logic-design 2>/dev/null),)
RUN ?= source digital-logic-design activate >/dev/null &&
else
RUN ?=
endif
SHELL := /bin/bash

all: sim

# Se compila siempre: así la simulación usa las opciones INVERTIR y CLICK de esta llamada.
sim: $(RTL) $(TB)
	$(IVERILOG) -Ptb_mando.INVERTIR_EJES=$(INVERTIR) -Ptb_mando.USAR_CLICK=$(CLICK) -o tb_mando.vvp $(TB) $(RTL)
	vvp -n tb_mando.vvp

wave: sim
	gtkwave tb_mando.vcd &

$(B)/mando.fs: $(RTL) $(RTL_PLACA) $(CST)
	mkdir -p $(B)
	$(RUN) yosys -q -p "chparam -set JUGADOR $(JUGADOR) -set INVERTIR_EJES $(INVERTIR) -set USAR_CLICK $(CLICK) $(TOP); synth_gowin -top $(TOP) -json $(B)/mando.json" \
	  $(RTL) $(RTL_PLACA) -l $(B)/yosys.log
	@echo "Mando del jugador $(JUGADOR), placa $(PLACA), INVERTIR=$(INVERTIR), CLICK=$(CLICK)" > $(B)/jugador.txt
	$(RUN) nextpnr-himbaechel --device GW1NR-LV9QN88PC6/I5 --vopt family=GW1N-9C \
	  --vopt cst=$(CST) --freq 27 \
	  --json $(B)/mando.json --write $(B)/mando_pnr.json -l $(B)/nextpnr.log 2> /dev/null \
	  || { echo "nextpnr falló: mira $(B)/nextpnr.log"; exit 1; }
	$(RUN) gowin_pack -d GW1N-9C -o $@ $(B)/mando_pnr.json

syn: $(B)/mando.fs

recursos: $(B)/mando.fs
	@grep -A 30 "Device utilisation" $(B)/nextpnr.log | grep -E "IOB|LUT4|ALU|DFF|BSRAM" | grep -v ": *0/"
	@grep "Max frequency" $(B)/nextpnr.log | tail -1

config: $(B)/mando.fs
	$(RUN) openFPGALoader -b tangnano9k $(B)/mando.fs

config-flash: $(B)/mando.fs
	$(RUN) openFPGALoader -b tangnano9k -f $(B)/mando.fs

clean:
	rm -rf tb_mando.vvp tb_mando.vcd build

.PHONY: all sim wave syn recursos config config-flash clean
