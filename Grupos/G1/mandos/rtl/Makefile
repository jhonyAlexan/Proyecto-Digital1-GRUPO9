# Simulación del periférico de mandos con Icarus Verilog y GTKWave.
#   make           simula con clk = 27 MHz e imprime PASA o NO PASA
#   make wave      abre las formas de onda en GTKWave (mandos.gtkw)
#   make emp       prueba el empaquetador (el lado del mando) con su testbench
#   make mutantes  mete 5 fallas a propósito en copias del RTL: el testbench debe detectarlas todas
#   make soc REPO=<raíz del repo>   SoC completo: el femtoRV32 lee 0x0047 (sección 5.2)
#   make clean     borra lo generado
RTL = perip_mandos.v uart_8n1.v desempaquetador.v
TB  = tb_mandos.v
IVERILOG = iverilog -g2012 -Wall -Wno-timescale
REPO ?= ../../../..

all: sim

tb_mandos.vvp: $(RTL) $(TB)
	$(IVERILOG) -o $@ $(TB) $(RTL)

sim: tb_mandos.vvp
	vvp -n tb_mandos.vvp

wave: sim
	gtkwave tb_mandos.vcd mandos.gtkw &

emp: tb_empaquetador.v empaquetador.v uart_8n1.v desempaquetador.v
	$(IVERILOG) -o tb_empaquetador.vvp tb_empaquetador.v empaquetador.v uart_8n1.v desempaquetador.v
	vvp -n tb_empaquetador.vvp

mutantes:
	bash mutantes.sh

# El SoC es el de projecto/consola con los cambios del G1 (SOC.v con cs[7:0] y el puerto RX_MANDOS).
# Se copia a build/ para no tocar la carpeta de la consola.
soc:
	@test -d $(REPO)/projecto/consola || { echo "No encuentro $(REPO)/projecto/consola; use make soc REPO=<raiz del repo>"; exit 1; }
	rm -rf build && mkdir -p build && cp -r $(REPO)/projecto/consola build/consola
	cp soc/SOC.v build/consola/rtl/SOC.v
	mkdir -p build/consola/rtl/mandos && cp $(RTL) build/consola/rtl/mandos/
	cp soc/tb_soc_mandos.v soc/mandos_prueba.hex build/consola/
	cd build/consola && iverilog -g2012 -DBENCH -o tb_soc_mandos.vvp -s tb_soc_mandos tb_soc_mandos.v \
	  rtl/SOC.v rtl/chip_select.v rtl/cpu/femtorv32_quark.v rtl/memory/Memory.v \
	  rtl/uart/perip_uart.v rtl/uart/uart.v rtl/mult/perip_mult.v rtl/mult/mult.v rtl/perip_gpio.v \
	  rtl/mandos/perip_mandos.v rtl/mandos/uart_8n1.v rtl/mandos/desempaquetador.v && \
	  vvp -n tb_soc_mandos.vvp | grep -v readmemh

clean:
	rm -rf tb_mandos.vvp tb_mandos.vcd tb_empaquetador.vvp tb_empaquetador.vcd build

.PHONY: all sim emp wave mutantes soc clean
