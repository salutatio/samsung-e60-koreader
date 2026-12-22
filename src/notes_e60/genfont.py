#!/usr/bin/env python3
# genfont.py : genere police.h (police bitmap 1 bit/pixel, Latin-1) pour notes_e60.c
# Outil HOTE seulement (construction). Usage : python3 -I genfont.py police.ttf > police.h
# 1 bit/pixel : la barre d'outils doit pouvoir etre rafraichie en mode DU (noir/blanc seul).
import sys
from PIL import Image, ImageDraw, ImageFont

TTF = sys.argv[1]
SIZES = [("petit", 10), ("moyen", 22)]
FR = "ÀÂÇÈÉÊËÎÏÔÙÛàâäçèéêëîïôöùûü«»°"
CHARS = list(range(32, 127)) + [ord(c) for c in FR]

print("/* genere par genfont.py depuis %s - ne pas modifier */" % TTF.split("/")[-1])
print("struct glyphe { unsigned short off; signed char bx, by; unsigned char w, h, adv; };")
print("struct police { const struct glyphe *g; const unsigned char *bits; };")
for name, size in SIZES:
    f = ImageFont.truetype(TTF, size)
    bits = bytearray()
    gl = []
    for c in range(256):
        if c not in CHARS:
            gl.append((0, 0, 0, 0, 0, 0)); continue
        ch = chr(c)
        adv = int(round(f.getlength(ch)))
        W = H = size * 2
        img = Image.new("1", (W, H), 0)
        d = ImageDraw.Draw(img); d.fontmode = "1"
        d.text((8, 0), ch, font=f, fill=1)
        bb = img.getbbox()
        if not bb:
            gl.append((len(bits), 0, 0, 0, 0, adv)); continue
        x0, y0, x1, y1 = bb
        px = img.load()
        off = len(bits)
        for y in range(y0, y1):
            b = n = 0
            for x in range(x0, x1):
                b = (b << 1) | (1 if px[x, y] else 0); n += 1
                if n == 8: bits.append(b); b = n = 0
            if n: bits.append(b << (8 - n))
        gl.append((off, x0 - 8, y0, x1 - x0, y1 - y0, adv))
    assert len(bits) < 65536
    print("static const unsigned char bits_%s[%d] = {" % (name, len(bits)))
    for i in range(0, len(bits), 24):
        print("  " + ",".join(str(b) for b in bits[i:i + 24]) + ",")
    print("};")
    print("static const struct glyphe glyphes_%s[256] = {" % name)
    for g in gl: print("  {%d,%d,%d,%d,%d,%d}," % g)
    print("};")
    print("static const struct police police_%s = { glyphes_%s, bits_%s };" % (name, name, name))
