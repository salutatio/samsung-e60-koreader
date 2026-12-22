#!/usr/bin/env python3
# genfont.py : genere font_data.h (police bitmap 4 bits/pixel, Latin-1) pour menu_e60.c
# Outil HOTE seulement (construction). Usage : python3 genfont.py police.ttf > font_data.h
import sys
from PIL import Image, ImageDraw, ImageFont

TTF = sys.argv[1]
SIZES = [("grand", 46), ("moyen", 32), ("petit", 26)]
# ASCII imprimable + lettres accentuees du francais (Latin-1) ; autres caracteres -> '?'
FR = "ÀÂÄÇÈÉÊËÎÏÔÖÙÛÜàâäçèéêëîïôöùûüÿ«»°"
CHARS = list(range(32, 127)) + [ord(c) for c in FR]

out = []
out.append("/* genere par genfont.py depuis %s - ne pas modifier */" % TTF.split("/")[-1])
out.append("struct glyph { unsigned int off; signed char bx, by; unsigned char w, h, adv; };")
out.append("struct font { const struct glyph *g; const unsigned char *bits; int asc, height; };")
for name, size in SIZES:
    f = ImageFont.truetype(TTF, size)
    asc, desc = f.getmetrics()
    bits = bytearray()
    glyphs = []
    for c in range(256):
        if c not in CHARS:
            glyphs.append((0, 0, 0, 0, 0, 0)); continue
        ch = chr(c)
        adv = int(round(f.getlength(ch)))
        bb = f.getbbox(ch)  # relatif a l'origine (haut = ascent)
        x0, y0, x1, y1 = bb
        w, h = max(0, x1 - x0), max(0, y1 - y0)
        if w == 0 or h == 0:
            glyphs.append((len(bits), 0, 0, 0, 0, adv)); continue
        img = Image.new("L", (w, h), 0)
        ImageDraw.Draw(img).text((-x0, -y0), ch, font=f, fill=255)
        px = img.load()
        off = len(bits)
        row = []
        for y in range(h):
            for x in range(w):
                row.append(px[x, y] >> 4)
        if len(row) & 1: row.append(0)
        for i in range(0, len(row), 2):
            bits.append((row[i] << 4) | row[i + 1])
        assert -128 <= x0 < 128 and -128 <= y0 < 128 and w < 256 and h < 256 and adv < 256
        glyphs.append((off, x0, y0, w, h, adv))
    assert len(bits) < (1 << 24), (name, len(bits))
    out.append("static const unsigned char bits_%s[%d] = {" % (name, len(bits)))
    for i in range(0, len(bits), 24):
        out.append("  " + ",".join(str(b) for b in bits[i:i + 24]) + ",")
    out.append("};")
    out.append("static const struct glyph glyphs_%s[256] = {" % name)
    for g in glyphs:
        out.append("  {%d,%d,%d,%d,%d,%d}," % g)
    out.append("};")
    out.append("static const struct font font_%s = { glyphs_%s, bits_%s, %d, %d };" % (name, name, name, asc, asc + desc))
print("\n".join(out))
