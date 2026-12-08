# ============================================================================
# Archivo: Grupos/G2/rtl/Makefile
# Descripción: Automatización de simulación (Icarus Verilog / GTKWave) y
#              verificación de síntesis (Yosys + nextpnr) para el Subgrupo G2.
#
# Bancos de prueba (ambos autoverificados, terminan en PASA o FALLA):
#   tb_spi_flash_controller  nucleo SPI Modo 0 (FSM T0-T12, len, done, cs_hold)
#   tb_peripheral_spi_flash  adaptador MMIO (decodificador, start, d_out, handshake)
# Los dos usan tb/asmd_cov_monitor.v para comprobar que cada caso ejercita las
# filas T0-T12 de la tabla ASMD (README G2, seccion 3.5).
#
# 'make sim' devuelve codigo de salida distinto de cero si algun banco da FALLA.
# ============================================================================

# Herramientas del flujo abierto
IVERILOG = iverilog
VVP      = vvp
GTKWAVE  = gtkwave
YOSYS    = yosys
NEXTPNR  = nextpnr-himbaechel
PACK     = gowin_pack

# Parámetros de la FPGA Sipeed Tang Nano 9K
DEVICE   = GW1NR-LV9QN88PC6/I5
FAMILY   = GW1N-9C
FREQ     = 27
TOP      ?= peripheral_spi_flash

# Bancos de prueba
TB_CTRL  = tb_spi_flash_controller
TB_PERI  = tb_peripheral_spi_flash
WAVE_TB  ?= $(TB_PERI)

# Directorio de artefactos temporales (no subir al repositorio)
BUILD_DIR = build

# Archivos fuente RTL vigentes del Subgrupo G2
CORE_SRC = spi_flash_controller.v
RTL_SRCS = $(CORE_SRC) peripheral_spi_flash.v
COV_SRC  = tb/asmd_cov_monitor.v
CST      = g2_flash.cst

.PHONY: all sim sim-ctrl sim-peri wave lint synth pnr clean help

all: sim

$(BUILD_DIR):
	mkdir -p $(BUILD_DIR)

# ----------------------------------------------------------------------------
# 1. Simulación autoverificada con Icarus Verilog (-Wall: sin avisos esperados)
# ----------------------------------------------------------------------------
$(BUILD_DIR)/$(TB_CTRL).vvp: $(CORE_SRC) tb/$(TB_CTRL).v $(COV_SRC) | $(BUILD_DIR)
	$(IVERILOG) -g2005 -Wall -s $(TB_CTRL) -o $@ $(CORE_SRC) tb/$(TB_CTRL).v $(COV_SRC)

$(BUILD_DIR)/$(TB_PERI).vvp: $(RTL_SRCS) tb/$(TB_PERI).v $(COV_SRC) | $(BUILD_DIR)
	$(IVERILOG) -g2005 -Wall -s $(TB_PERI) -o $@ $(RTL_SRCS) tb/$(TB_PERI).v $(COV_SRC)

sim-ctrl: $(BUILD_DIR)/$(TB_CTRL).vvp
	$(VVP) -n $< | tee $(BUILD_DIR)/$(TB_CTRL).log
	@grep -q "RESULTADO GLOBAL: PASA" $(BUILD_DIR)/$(TB_CTRL).log \
		|| { echo "*** $(TB_CTRL): FALLA ***"; exit 1; }

sim-peri: $(BUILD_DIR)/$(TB_PERI).vvp
	$(VVP) -n $< | tee $(BUILD_DIR)/$(TB_PERI).log
	@grep -q "RESULTADO GLOBAL: PASA" $(BUILD_DIR)/$(TB_PERI).log \
		|| { echo "*** $(TB_PERI): FALLA ***"; exit 1; }

sim: sim-ctrl sim-peri
	@echo ""
	@echo "=== G2: $(TB_CTRL) y $(TB_PERI) -> PASA ==="

# ----------------------------------------------------------------------------
# 2. Visualización de formas de onda en GTKWave (WAVE_TB=tb_spi_flash_controller
#    para ver el banco del nucleo; por defecto el del adaptador)
# ----------------------------------------------------------------------------
wave:
	$(MAKE) sim-$(if $(filter $(WAVE_TB),$(TB_CTRL)),ctrl,peri)
	$(GTKWAVE) $(WAVE_TB).vcd &

# ----------------------------------------------------------------------------
# 3. Chequeo de jerarquía y ausencia de latches (Yosys) y compilación limpia
#    con Icarus Verilog (-Wall, sin generar salida)
# ----------------------------------------------------------------------------
lint: $(RTL_SRCS)
	$(IVERILOG) -g2005 -Wall -t null -s $(TOP) $(RTL_SRCS)
	$(YOSYS) -p "read_verilog $(RTL_SRCS); hierarchy -check -top $(TOP); proc; opt; check -assert"

# ----------------------------------------------------------------------------
# 4. Síntesis tecnológica para Gowin (verifica inferencia lógica sin pines del SoC)
# ----------------------------------------------------------------------------
synth: $(RTL_SRCS) | $(BUILD_DIR)
	$(YOSYS) -p "read_verilog $(RTL_SRCS); synth_gowin -top $(TOP) -json $(BUILD_DIR)/$(TOP).json"

# ----------------------------------------------------------------------------
# 5. Place & Route y empaquetado de bitstream (requiere wrapper físico con clk/rst_n)
# ----------------------------------------------------------------------------
pnr: synth $(CST)
	$(NEXTPNR) --json $(BUILD_DIR)/$(TOP).json --write $(BUILD_DIR)/$(TOP)_pnr.json \
		--device $(DEVICE) --freq $(FREQ) --vopt family=$(FAMILY) --vopt cst=$(CST)
	$(PACK) -d $(FAMILY) --use_mspi_as_gpio -o $(BUILD_DIR)/$(TOP).fs $(BUILD_DIR)/$(TOP)_pnr.json

# ----------------------------------------------------------------------------
# 6. Limpieza de archivos temporales de simulación y síntesis
# ----------------------------------------------------------------------------
clean:
	rm -rf $(BUILD_DIR) *.vcd *.vvp

help:
	@echo "Objetivos disponibles en Grupos/G2/rtl/:"
	@echo "  make sim       - Corre los dos bancos ($(TB_CTRL) y $(TB_PERI)); falla si alguno da FALLA"
	@echo "  make sim-ctrl  - Solo el banco del nucleo SPI ($(TB_CTRL))"
	@echo "  make sim-peri  - Solo el banco del adaptador MMIO ($(TB_PERI))"
	@echo "  make wave      - Simula y abre el .vcd en GTKWave (WAVE_TB=$(TB_CTRL) o $(TB_PERI))"
	@echo "  make lint      - Icarus -Wall + Yosys: jerarquia y ausencia de latches"
	@echo "  make synth     - Sintetiza $(TOP) con Yosys para arquitectura Gowin"
	@echo "  make pnr       - Place & Route y gowin_pack (--use_mspi_as_gpio)"
	@echo "  make clean     - Elimina build/ y archivos temporales .vvp/.vcd"
