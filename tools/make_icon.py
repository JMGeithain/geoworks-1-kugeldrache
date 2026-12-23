#!/usr/bin/env python3
"""Zeichnet icon/icon_kugeldr.pcx (64 x 40, 8-Bit-PCX): Funki spuckt Feuerkugeln
auf einen Stein. Farbe 13 (durchsichtig) wird Index 0,
1..16 = GEOS-Farbe + 1. Copyright 2026 Johannes Möller, Syhra - Apache License 2.0"""
from pathlib import Path
import struct
import numpy as np
import make_art as ma

W, H = 64, 40
d = ma.dragon(look=1, mouth=2)                      # 64 x 56, wird auf den Kopf zugeschnitten
a = np.full((H, W), ma.T)
part = d[2:42, 0:60]; a[:, 0:60] = part
def put(img, x, y):
    h, w = img.shape; t = a[y:y+h, x:x+w]; img = img[:t.shape[0], :t.shape[1]]; t[:] = np.where(img == ma.T, t, img)
put(ma.ball(0), 53, 2)
img = np.where(a == ma.T, 0, a + 1).tolist()

def rle(row):
    out, i = bytearray(), 0
    while i < len(row):
        n = 1
        while i + n < len(row) and row[i + n] == row[i] and n < 63: n += 1
        if n > 1 or row[i] >= 0xC0: out += bytes((0xC0 | n, row[i]))
        else: out.append(row[i])
        i += n
    return out

hdr = struct.pack('<BBBBHHHHHH', 10, 5, 1, 8, 0, 0, W - 1, H - 1, 72, 72)
hdr += b'\0' * 48 + bytes((0, 1)) + struct.pack('<HH', W, 1) + b'\0' * 58
pal = bytearray(768)
for i, rgb in enumerate(ma.PAL): pal[3 * i + 3:3 * i + 6] = bytes(rgb)
out = Path(__file__).resolve().parent.parent / 'icon' / 'icon_kugeldr.pcx'
out.write_bytes(hdr + b''.join(rle(r) for r in img) + b'\x0c' + pal)
ma.rgb(np.where(a == ma.T, 7, a)).resize((512, 320), 0).save(out.parent.parent / 'out' / 'icon.png')
