#!/bin/bash
# Carga un programa ya compilado en la ESP32-C3 que esté conectada por USB.
# Uso:  bash cargar_c3.sh programa.bin   (el .merged.bin que exporta Arduino)
# Conecta solo una C3 a la vez.
set -e
BIN="$1"
if [ -z "$BIN" ] || [ ! -f "$BIN" ]; then
  echo "Uso: bash cargar_c3.sh programa.bin   (el .merged.bin que exporta Arduino)"
  exit 1
fi

# 1. Puerto de la C3: el que dice Espressif
PUERTO=$(ls /dev/serial/by-id/ 2>/dev/null | grep -i espressif | head -1)
if [ -z "$PUERTO" ]; then
  echo "No veo ninguna ESP32-C3. Revisa el cable USB (que sea de datos)."
  echo "Si sigue igual: deja oprimido BOOT, oprime y suelta RST, suelta BOOT y repite."
  exit 1
fi
PUERTO=/dev/serial/by-id/$PUERTO
echo "C3 en: $PUERTO"

# 2. esptool: primero el que trae el IDE de Arduino, si no el del sistema
ESPTOOL=$(ls -d ~/.arduino15/packages/esp32/tools/esptool_py/*/esptool 2>/dev/null | tail -1)
if [ -n "$ESPTOOL" ] && [ -x "$ESPTOOL" ]; then
  CMD="$ESPTOOL"
elif command -v esptool >/dev/null; then
  CMD=esptool
elif command -v esptool.py >/dev/null; then
  CMD=esptool.py
elif python3 -c "import esptool" 2>/dev/null; then
  CMD="python3 -m esptool"
else
  echo "Falta esptool. Instálalo con:  sudo apt install -y esptool   y repite."
  exit 1
fi
echo "Usando: $CMD"

# 3. Cargar (el archivo ya trae el arranque, las particiones y el programa)
$CMD --chip esp32c3 --port "$PUERTO" --baud 460800 write_flash 0x0 "$BIN"
echo
echo "Listo. Para ver lo que escribe la C3:  bash monitor.sh c3"
