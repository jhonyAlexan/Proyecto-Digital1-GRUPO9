BOARD  = tangnano9k
FAMILY = GW1N-9C
DEVICE = GW1NR-LV9QN88PC6/I5

.PHONY: all prog sim clean sim_mando sim_tabla

all: top.fs

top.json: top.v spi_master.v detector_golpe.v uart_tx.v
	yosys -p "read_verilog top.v spi_master.v detector_golpe.v uart_tx.v; synth_gowin -top top -json top.json"

top_pnr.json: top.json tangnano9k.cst
	nextpnr-himbaechel --json top.json --write top_pnr.json --device $(DEVICE) --vopt family=$(FAMILY) --vopt cst=tangnano9k.cst

top.fs: top_pnr.json
	gowin_pack -d $(FAMILY) -o top.fs top_pnr.json

prog: top.fs
	openFPGALoader -b $(BOARD) top.fs

sim: tb_imu.v spi_master.v
	iverilog -g2012 -o sim_spi.vvp spi_master.v tb_imu.v
	vvp sim_spi.vvp

sim_mando: tb_sim_mando.v detector_golpe.v
	iverilog -g2012 -o sim_mando.vvp detector_golpe.v tb_sim_mando.v
	vvp sim_mando.vvp

sim_tabla: tb_spi_master_tabla.v spi_master.v
	iverilog -g2012 -o sim_tabla.vvp spi_master.v tb_spi_master_tabla.v
	vvp sim_tabla.vvp

clean:
	rm -f top.json top_pnr.json top_pnr.json top.fs *.vvp *.vcd
