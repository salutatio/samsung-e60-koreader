#!/usr/bin/env python3
# fb2png.py : convertit une image fb0 E60 (600x800, 4 bpp, ligne 300, x pair = quartet haut) en PNG
import sys
from PIL import Image
d = open(sys.argv[1], "rb").read()
assert len(d) == 240000, len(d)
im = Image.new("L", (600, 800))
px = im.load()
for y in range(800):
    for xb in range(300):
        b = d[y * 300 + xb]
        px[2 * xb, y] = (b >> 4) * 17
        px[2 * xb + 1, y] = (b & 15) * 17
im.save(sys.argv[2])
