#!/usr/bin/env python3
"""Convierte los paneles que guarda tb_consola.v (build/*.txt, 4096 dígitos 0-7)
en imágenes PNG de 384 x 384 con un borde gris (para que se vea el marco blanco).
Uso: python3 sim/panel_png.py build/*.txt"""
import sys, zlib, struct

COLORES = [(0, 0, 0), (40, 90, 255), (30, 200, 60), (0, 210, 210),
           (230, 40, 40), (220, 60, 220), (240, 210, 40), (255, 255, 255)]
ESCALA = 6
BORDE = 6
GRIS = (70, 70, 70)

def png(nombre, pix):
    ancho = alto = 64 * ESCALA + 2 * BORDE
    filas = b""
    for y in range(alto):
        fila = bytearray([0])
        for x in range(ancho):
            px, py = x - BORDE, y - BORDE
            if 0 <= px < 64 * ESCALA and 0 <= py < 64 * ESCALA:
                fila += bytes(pix[(py // ESCALA) * 64 + px // ESCALA])
            else:
                fila += bytes(GRIS)
        filas += bytes(fila)
    def trozo(t, d):
        return struct.pack(">I", len(d)) + t + d + struct.pack(">I", zlib.crc32(t + d) & 0xFFFFFFFF)
    datos = (b"\x89PNG\r\n\x1a\n" + trozo(b"IHDR", struct.pack(">IIBBBBB", ancho, alto, 8, 2, 0, 0, 0))
             + trozo(b"IDAT", zlib.compress(filas)) + trozo(b"IEND", b""))
    open(nombre, "wb").write(datos)

for txt in sys.argv[1:]:
    s = open(txt).read().strip()
    pix = [COLORES[int(c)] if c.isdigit() else (90, 90, 90) for c in s]
    salida = txt[:-4] + ".png"
    png(salida, pix)
    print(salida)
