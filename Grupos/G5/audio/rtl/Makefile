# Periférico de audio: simulación con Icarus Verilog y GTKWave, y prueba en la Tang Nano 9K.
#   make             simula con clk = 27 MHz (CICLOS_BCLK = 18) e imprime PASA o NO PASA
#   make sim25       lo mismo con clk = 25 MHz (CICLOS_BCLK = 16)
#   make wave        abre las formas de onda en GTKWave
#   make sim-placa   simula el módulo superior de la Tang Nano 9K (placas/tangnano9k)
#   make syn         sintetiza, ubica y empaqueta: build/tangnano9k.fs
#   make recursos    muestra los recursos usados y la frecuencia máxima
#   make config      carga el diseño en la tarjeta (se pierde al desconectarla)
#   make clean       borra lo generado
# La síntesis usa el mismo flujo del laboratorio FemtoRV: yosys, nextpnr-himbaechel,
# gowin_pack y openFPGALoader.
RTL = peripheral_audio.v audio_regs.v audio_tiempos.v audio_nco.v i2s_tx.v
TB  = tb_audio.v
IVERILOG = iverilog -g2012 -Wall -Wno-timescale
PLACA = placas/tangnano9k
B = build

# Activa el entorno del curso si está instalado (igual que en el laboratorio FemtoRV)
ifneq ($(shell command -v digital-logic-design 2>/dev/null),)
RUN ?= source digital-logic-design activate >/dev/null &&
else
RUN ?=
endif
SHELL := /bin/bash

all: sim

tb_audio.vvp: $(RTL) $(TB)
	$(IVERILOG) -o $@ $(TB) $(RTL)

tb_audio25.vvp: $(RTL) $(TB)
	$(IVERILOG) -P tb_audio.CICLOS_BCLK=16 -P tb_audio.T_CLK=40000 -o $@ $(TB) $(RTL)

sim: tb_audio.vvp
	vvp -n tb_audio.vvp

sim25: tb_audio25.vvp
	vvp -n tb_audio25.vvp

wave: sim
	gtkwave tb_audio.vcd audio.gtkw &

# ---------------------------------------------------------------- Tang Nano 9K
tb_top_placa.vvp: $(RTL) $(PLACA)/top_audio_tangnano9k.v $(PLACA)/tb_top_placa.v
	$(IVERILOG) -o $@ $(PLACA)/tb_top_placa.v $(PLACA)/top_audio_tangnano9k.v $(RTL)

sim-placa: tb_top_placa.vvp
	vvp -n tb_top_placa.vvp

$(B)/tangnano9k.fs: $(RTL) $(PLACA)/top_audio_tangnano9k.v $(PLACA)/tangnano9k.cst
	mkdir -p $(B)
	$(RUN) yosys -q -p "synth_gowin -top top_audio_tangnano9k -json $(B)/tangnano9k.json" \
	  $(RTL) $(PLACA)/top_audio_tangnano9k.v -l $(B)/yosys.log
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

clean:
	rm -rf tb_audio.vvp tb_audio25.vvp tb_audio.vcd tb_top_placa.vvp tb_top_placa.vcd $(B)

.PHONY: all sim sim25 wave sim-placa syn recursos config clean
