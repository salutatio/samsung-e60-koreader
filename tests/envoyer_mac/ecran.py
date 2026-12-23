"""Simulateur de l'écran de la liseuse : niveaux du protocole -> réflectance mesurée -> flou de l'œil -> valeur codée sRGB.
La table des gris est lue dans tools/envoyer_mac/src/logique.js (ECRAN), seul endroit où elle est écrite."""
import os, re
import numpy as np
LOGIQUE = os.path.join(os.path.dirname(os.path.abspath(__file__)), "../../tools/envoyer_mac/src/logique.js")
ECRAN = np.array([float(v) for v in re.search(r"var ECRAN = \[([^\]]+)\]", open(LOGIQUE).read()).group(1).split(",")])   # % du blanc du fond, codé sRGB
def lin(c): c = np.asarray(c, float); return np.where(c <= .04045, c / 12.92, ((np.maximum(c, 0) + .055) / 1.055) ** 2.4)
def cod(l): l = np.asarray(l, float); return np.where(l <= .0031308, 12.92 * l, 1.055 * np.maximum(l, 0) ** (1 / 2.4) - .055)
CODE = ECRAN / ECRAN[-1]; TON = 255 * (ECRAN - ECRAN[0]) / (ECRAN[-1] - ECRAN[0])          # aperçu (0..1) ; ton ramené à noir = 0, blanc = 255
def reflet(ton): return lin(CODE[0] + np.asarray(ton, float) / 255 * (1 - CODE[0]))        # réflectance voulue pour un gris 0..255 du document
def flou(a, s):
    k = np.exp(-np.arange(-int(4 * s) - 1, int(4 * s) + 2) ** 2 / (2 * s * s)); k /= k.sum(); m = len(k) // 2
    for axe in (0, 1): a = np.apply_along_axis(lambda v: np.convolve(np.pad(v, m, "edge"), k, "valid"), axe, a)
    return a
def vu(niveaux, s=1.2): return tonvu(flou(lin(CODE)[np.asarray(niveaux) >> 1], s))         # 1,2 pixel : 0,18 mm, soit 1,7 minute d'arc à 37 cm
def voulu(gris, s=1.2): return tonvu(flou(reflet(gris), s))
def tonvu(r): return (cod(r) - CODE[0]) / (1 - CODE[0]) * 255
