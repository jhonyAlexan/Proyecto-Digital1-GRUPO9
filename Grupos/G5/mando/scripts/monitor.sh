#!/bin/bash
# Muestra en la terminal lo que escribe una tarjeta por su USB. Salir: Ctrl+C
#   bash monitor.sh c3      la ESP32-C3 conectada (115200)
#   bash monitor.sh tang    la UART de la Tang Nano 9K de la consola (115200)
case "$1" in
  c3)   PUERTO=$(ls /dev/serial/by-id/ 2>/dev/null | grep -i espressif | head -1) ;;
  tang) PUERTO=$(ls /dev/serial/by-id/ 2>/dev/null | grep -i sipeed | tail -1) ;;
  *)    echo "Uso: bash monitor.sh c3   o   bash monitor.sh tang"; exit 1 ;;
esac
if [ -z "$PUERTO" ]; then
  echo "No encuentro la tarjeta. Conectados ahora:"; ls -l /dev/serial/by-id/ 2>/dev/null
  exit 1
fi
PUERTO=/dev/serial/by-id/$PUERTO
echo "Leyendo $PUERTO (Ctrl+C para salir)"
stty -F "$PUERTO" 115200 raw -echo
exec cat "$PUERTO"
