#!/bin/bash
# ESP32 DevKit (la placa grande, chip USB CP2102, CH340 o CH9102): cargar un programa o ver su monitor.
# Uso:  bash esp32.sh cargar programa.bin   (el .merged.bin que exporta Arduino)
#       bash esp32.sh monitor
# Busca la DevKit por su chip USB y descarta la Tang Nano 9K (su depurador también crea puertos
# /dev/ttyUSB) y las ESP32-C3. Así funciona aunque la Tang esté conectada al mismo PC.
MODO="${1:-}"
BIN="${2:-}"
if [ "$MODO" != "cargar" ] && [ "$MODO" != "monitor" ]; then
  echo "Uso: bash esp32.sh cargar programa.bin   |   bash esp32.sh monitor"
  exit 1
fi

# 1. Puerto de la DevKit
PUERTO=""
for f in /dev/serial/by-id/*; do
  [ -e "$f" ] || continue
  case "$f" in
    *[Ss][Ii][Pp][Ee][Ee][Dd]*|*Espressif*|*FTDI*|*Debugger*|*JTAG*|*Bouffalo*|*BL702*) continue ;;
  esac
  PUERTO="$f"
  break
done
if [ -z "$PUERTO" ]; then
  echo "No encuentro la DevKit. Puertos serie conectados:"
  ls -l /dev/serial/by-id/ 2>/dev/null || echo "  ninguno"
  echo "Dispositivos USB:"
  lsusb | grep -v "root hub"
  echo
  echo "Si no aparece CP210x, 1a86 o QinHeng: el cable es solo de carga, cámbialo."
  echo "Si aparece 1a86 pero no hay puerto: sudo apt remove -y brltty  y vuelve a conectar la DevKit."
  exit 1
fi
echo "DevKit en: $PUERTO"

# 2. Monitor: lo que imprime el programa, a 115200 baudios
if [ "$MODO" = "monitor" ]; then
  echo "Presiona EN en la DevKit sin tocar la palanca. Para salir: Ctrl+C"
  stty -F "$PUERTO" 115200 raw -echo -hupcl
  exec cat "$PUERTO"
fi

# 3. Cargar
if [ -z "$BIN" ] || [ ! -f "$BIN" ]; then
  echo "Uso: bash esp32.sh cargar programa.bin   (el .merged.bin que exporta Arduino)"
  exit 1
fi
ESPTOOL=$(ls -d ~/.arduino15/packages/esp32/tools/esptool_py/*/esptool 2>/dev/null | sort -V | tail -1)
if [ -n "$ESPTOOL" ] && [ -x "$ESPTOOL" ]; then
  CMD="$ESPTOOL"
elif command -v esptool >/dev/null; then
  CMD=esptool
elif command -v esptool.py >/dev/null; then
  CMD=esptool.py
else
  echo "Falta esptool. Instálalo con:  sudo apt install -y esptool   y repite."
  exit 1
fi
# 115200 baudios: tarda más que 460800, pero aguanta un cable micro USB malo.
# Carga la DevKit sin cables al mando: un cable en RX0 o TX0 corta la carga
# («No more data» o «The serial TX path seems to be down»).
echo "Cargando $BIN. Si se queda en 'Connecting...', mantén presionado BOOT."
$CMD --chip esp32 --port "$PUERTO" --baud 115200 write_flash 0x0 "$BIN"
echo
echo "Listo. Para ver lo que escribe la DevKit:  bash esp32.sh monitor"
