"""Référence indépendante du calcul (rien n'est repris de logique.js) : Pillow, numpy, hashlib, fractions."""
import numpy as np
from fractions import Fraction
from PIL import Image

def ajuster(sl, sh, W, H):   # image entière centrée
    e = min(Fraction(W, sl), Fraction(H, sh)); a = lambda v: int(v + Fraction(1, 2))
    l, h = min(W, max(1, a(sl * e))), min(H, max(1, a(sh * e)))
    return (W - l) // 2, (H - h) // 2, l, h
import ecran as E
UTILES = [k for k in range(8) if all(E.ECRAN[k] - E.ECRAN[j] >= 3 for j in range(k))]   # gris distincts ; doublons écartés
NIV = [min((2 * k, 2 * k + 1), key=lambda n: abs(17 * n - E.TON[k])) if 0 < k < 7 else 15 * (k == 7) for k in UTILES]
REFL = E.reflet(E.TON[UTILES])   # lumière des gris distincts
def _proche(v):
    if v > 249: return 15
    ancien = E.TON[min(range(16), key=lambda k: (abs(v - 17 * k), -k)) // 2]; k = min(range(len(UTILES)), key=lambda k: (abs(E.TON[UTILES[k]] - v), k))
    return NIV[min(k, max(j for j in range(len(UTILES)) if E.TON[UTILES[j]] <= ancien))]   # jamais plus clair que l'arrondi à 16 niveaux
SIMPLE = np.array([_proche(v) for v in range(256)], np.uint8)
def simple(g): return SIMPLE[g]
def quadrille(v, H, W):   # teinte unie : quart le plus proche entre deux gris réels, points clairs ajoutés en diagonale
    r = float(E.reflet(v)); c = [(abs(r - (REFL[k] + q / 4 * (REFL[k + 1] - REFL[k]))), k, q) for k in range(len(REFL) - 1) for q in range(5) if REFL[k] <= r + 1e-12 and r <= REFL[k + 1] + 1e-12]; _, k, q = min(c)
    clairs = [(0, 0), (1, 1), (0, 1), (1, 0)][:q]; return np.array([[NIV[k + ((y % 2, x % 2) in clairs)] for x in range(W)] for y in range(H)], np.uint8)
def emballer(n):
    n = n.reshape(-1, 2); return (n[:, 0] * 16 + n[:, 1]).astype(np.uint8).tobytes()
def deballer(b):
    a = np.frombuffer(b, np.uint8); return np.stack([a >> 4, a & 15], 1).reshape(800, 600)
def _matrice(n, a, z, out):   # noyau bicubique a = -0,5, élargi à la réduction
    ec = (z - a) / out; f = max(1, ec); c = a + (np.arange(out) + .5) * ec
    d = np.abs((np.arange(n) + .5 - c[:, None]) / f)
    m = np.where(d < 1, 1.5 * d ** 3 - 2.5 * d ** 2 + 1, np.where(d < 2, -.5 * d ** 3 + 2.5 * d ** 2 - 4 * d + 2, 0))
    return m / m.sum(1, keepdims=True)
def echelle(im, W, H, boite=None):   # produit de matrices, arrondi à 8 bits entre les deux passes
    x0, y0, x1, y1 = boite or (0, 0, im.width, im.height); q = lambda v: np.floor(v.clip(0, 255) + .5)
    return q(_matrice(im.height, y0, y1, H) @ q(np.asarray(im).astype(float) @ _matrice(im.width, x0, x1, W).T)).astype(int)
# ---- version 2 : mêmes définitions que logique.js, écrites autrement (parcours en largeur, boucles naïves) ----
from collections import deque
def _groupes(ok, meme):   # étiquettes par parcours en largeur, 4 voisins
    H, W = ok.shape; e = np.full((H, W), -1); n = 0
    for y in range(H):
        for x in range(W):
            if not ok[y, x] or e[y, x] >= 0: continue
            e[y, x] = n; f = deque([(y, x)])
            while f:
                a, b = f.popleft()
                for c, d in ((a - 1, b), (a + 1, b), (a, b - 1), (a, b + 1)):
                    if 0 <= c < H and 0 <= d < W and ok[c, d] and e[c, d] < 0 and meme(a, b, c, d): e[c, d] = n; f.append((c, d))
            n += 1
    return e, n
def _plages(g):
    H, W = g.shape; e, n = _groupes(np.ones((H, W), bool), lambda a, b, c, d: g[a, b] == g[c, d]); t = np.bincount(e.ravel(), minlength=n); b = np.zeros(n, int); s = np.zeros(n, int)
    for p, q, u, v in ((e[:, 1:], e[:, :-1], g[:, 1:], g[:, :-1]), (e[1:], e[:-1], g[1:], g[:-1])):
        m = p != q; dx = np.abs(u.astype(int) - v)[m] <= 8
        for k in (p[m], q[m]): np.add.at(b, k, 1); np.add.at(s, k, dx.astype(int))
    return e, t, b, s
def photos(g):
    """Masque des photos : plages douces, d'un seul tenant, de 1500 pixels au moins, aux tons étalés."""
    e, t, b, s = _plages(g); doux = (2 * s >= b)[e]; jeu = (g < 250) & (g > 2) & ((t[e] < 120) | doux); f, n = _groupes(jeu, lambda *a: True); sortie = np.zeros(g.shape, bool); bons = []; infos = []
    for k in range(n):
        m = f == k; aire = m.sum()
        ys, xs = np.nonzero(m); d = 2 * (doux & m).sum() >= aire; infos.append((m, aire, d, ys, xs))
        if aire < 1500 or not d: continue
        h = np.bincount(g[m], minlength=256).astype(int); r = h.copy(); num = den = 0
        for _ in range(5):
            c = [r[i - 1] + r[i] + r[i + 1] for i in range(1, 255)]; i = 1 + int(np.argmax(c)); num += c[i - 1]; z = slice(max(0, i - 7), i + 8); den += r[z].sum(); r[z] = 0
        if num / den < .5 and max(h[i:i + 24].sum() for i in range(256)) / aire < .85: bons.append((aire, ys.min(), ys.max(), xs.min(), xs.max(), k)); sortie |= m
    for k, (m, aire, d, ys, xs) in enumerate(infos):   # morceaux doux au milieu d'une photo : jugés sur leur premier pixel
        if d and any(4 * aire < a and y0 < ys[0] < y1 and x0 < xs[0] < x1 for a, y0, y1, x0, x1, _ in bons): sortie |= m
    return sortie
def tramer(g, m=None):   # diffusion d'erreur en lumière linéaire vers les gris distincts ; blanc et noir purs sans aucun point
    H, W = g.shape; f = E.reflet(g).copy(); n = simple(g).copy() if m is not None else np.zeros((H, W), np.uint8)
    for y in range(H):
        for x in range(W):
            if m is not None and not m[y, x]: continue
            if g[y, x] in (0, 255): n[y, x] = 15 * (g[y, x] == 255); continue
            k = min(range(len(REFL)), key=lambda k: (abs(f[y, x] - REFL[k]), -k)); n[y, x] = NIV[k]; e = f[y, x] - REFL[k]
            for dx, dy, p in ((1, 0, 7), (-1, 1, 3), (0, 1, 5), (1, 1, 1)):
                if 0 <= x + dx < W and y + dy < H and (m is None or m[y + dy, x + dx]): f[y + dy, x + dx] += e * p / 16
    return n
tramer_masque = tramer
def contraster(g, force, masque):
    H, W = g.shape; e, t, b, s = _plages(g); large = set(); gam = (1, 2.2, 4)[force]; o = g.astype(float).copy()
    for y in range(H - 4):
        for x in range(W - 4):
            if (e[y:y + 5, x:x + 5] == e[y, x]).all(): large.add(e[y, x])
    L_ = np.isin(e, list(large)); F = np.where(L_, g, 0)
    for y in range(H):
        for x in range(W):
            v = float(g[y, x]); z = (slice(max(0, y - 8), y + 9), slice(max(0, x - 8), x + 9)); M = float(F[z].max()); w = 1
            if v < 3 or v > 249 or masque[y, x] or L_[y, x] or M and v >= .96 * M: continue
            T = .96 * M
            if not M:
                G = float(g[z].max()); T = .92 * G; w = min(1, (g[z].mean() / G - .45) / .2)
                if v >= T or w <= 0: continue
            q = v + w * (T * (v / T) ** gam - v); z = (slice(max(0, y - 1), y + 2), slice(max(0, x - 1), x + 2)); c = g[z][L_[z] & (g[z] <= v)]
            o[y, x] = max(q, c.max()) if len(c) else q
    return np.floor(o.clip(0, 255) + .5).astype(int)
def cadre_fini(page, fini, rot):   # quatre coins tournés un par un
    P = []
    for x in (fini[0], fini[0] + fini[2]):
        for y in (fini[1], fini[1] + fini[3]):
            u, v = (x - page[0]) / page[2], 1 - (y - page[1]) / page[3]
            for _ in range(rot // 90 % 4): u, v = 1 - v, u
            P.append((u, v))
    return [min(p[0] for p in P), min(p[1] for p in P), max(p[0] for p in P), max(p[1] for p in P)]
