#!/usr/bin/env python3
"""traits2png.py : rend les pages de Notes E60 (fichiers .traits) en PNG haute definition.

Python 3 seul, aucune dependance (Mac, Linux, Windows).
  python3 traits2png.py page-0001.traits            -> page-0001@4x.png a cote
  python3 traits2png.py -e 3 -o sortie Notes_E60/   -> toutes les pages du dossier
Options : -e echelle (1 a 8, defaut 4, soit 668 points par pouce)
          -l lissage (0 a 6 passes, defaut 2 ; la liseuse affiche avec 1)
          -r rogner a l'encre (marge de 12 px liseuse), utile pour la reconnaissance
          -o dossier de sortie
Un fichier abime ou incomplet est rendu jusqu'au dernier trait entier, avec un avertissement.
"""
import argparse, math, os, struct, sys, zlib


def lire(chemin):
    """-> (largeur, hauteur, dpi, traits, complet) ; trait = (gomme, taille, [(x, y, p, t_ms)])"""
    with open(chemin, "r", encoding="ascii", errors="replace") as f:
        lignes = f.read().split("\n")
    if not lignes or lignes[0].strip() != "E60-TRAITS 1":
        raise ValueError("ce n'est pas un fichier E60-TRAITS 1")
    larg, haut, dpi, traits, complet = 600, 744, 167, [], False
    i = 1
    try:
        while i < len(lignes):
            m = lignes[i].split()
            i += 1
            if not m or m[0].startswith("#"):
                continue
            if m[0] == "PAGE":
                larg, haut, dpi = int(m[1]), int(m[2]), int(m[4])
            elif m[0] == "T":
                n = int(m[3])
                pts = []
                for l in lignes[i:i + n]:
                    x, y, p, t = l.split()
                    pts.append((int(x), int(y), int(p), int(t)))
                if len(pts) != n or i + n >= len(lignes):   # derniere ligne sans fin de ligne : douteuse
                    break
                traits.append((int(m[1]), int(m[2]), pts))
                i += n
            elif m[0] == "FIN":
                complet = int(m[1]) == len(traits)
                break
            else:
                break
    except (ValueError, IndexError):
        pass
    return larg, haut, dpi, traits, complet


def courbe_du_trait(gomme, taille, pts, passes):
    """Meme construction que notes_e60.c : filtre 1-2-1 puis quadratiques de milieu en milieu.
    Rend des disques (x, y, rayon) en pixels de la liseuse."""
    f = []
    for x, y, p, _ in pts:
        d = float(taille) if gomme else max(1.0, taille * (0.6 + 0.8 * p / 1023.0))
        f.append((x + 0.5, y + 0.5, d / 2))
    for _ in range(passes):
        if len(f) > 2:
            f = [f[0]] + [tuple((a[k] + 2 * b[k] + c[k]) / 4 for k in range(3))
                          for a, b, c in zip(f, f[1:], f[2:])] + [f[-1]]
    yield f[0]
    if len(f) < 2:
        return
    pos = f[0]
    segments = []
    for a, b in zip(f, f[1:]):
        m = tuple((a[k] + b[k]) / 2 for k in range(3))
        segments.append((pos, a, m))
        pos = m
    segments.append((pos, pos, f[-1]))
    for a, c, b in segments:
        lon = math.hypot(c[0] - a[0], c[1] - a[1]) + math.hypot(b[0] - c[0], b[1] - c[1])
        n = int(lon / max(0.15, min(a[2], b[2]) / 4)) + 1
        for i in range(1, n + 1):
            u = i / n
            v = 1 - u
            yield tuple(v * v * a[k] + 2 * u * v * c[k] + u * u * b[k] for k in range(3))


def disque(img, L, H, cx, cy, r, gomme):
    """Disque plein, bords horizontaux adoucis (noir = 0) ; la gomme peint en blanc."""
    for y in range(max(0, int(cy - r - 0.5)), min(H, int(cy + r + 0.5) + 1)):
        dy = abs(y + 0.5 - cy)
        # couverture verticale approchee, puis demi-corde
        cv = min(1.0, r + 0.5 - dy)
        if cv <= 0:
            continue
        dyc = max(0.0, min(dy, r - 0.5))
        w = math.sqrt(max(0.0, r * r - dyc * dyc))
        x0, x1 = max(0.0, cx - w), min(float(L), cx + w)
        if x1 <= x0:
            continue
        i0, i1 = int(math.ceil(x0)), int(x1)
        base = y * L
        if i1 > i0:
            if cv >= 1.0:
                img[base + i0:base + i1] = (b"\xff" if gomme else b"\x00") * (i1 - i0)
            else:
                for x in range(i0, i1):
                    _poser(img, base + x, cv, gomme)
        if i0 > x0:
            _poser(img, base + i0 - 1, cv * min(i0 - x0, x1 - x0), gomme)
        if x1 > i1 and i1 >= i0 and i1 < L:
            _poser(img, base + i1, cv * (x1 - i1), gomme)


def _poser(img, k, c, gomme):
    if gomme:
        v = int(255 * c)
        if v > img[k]:
            img[k] = v
    else:
        v = 255 - int(255 * c)
        if v < img[k]:
            img[k] = v


def rendre(larg, haut, traits, echelle=4, passes=2, rogner=False):
    L, H = larg * echelle, haut * echelle
    img = bytearray(b"\xff" * (L * H))
    for gomme, taille, pts in traits:
        for x, y, r in courbe_du_trait(gomme, taille, pts, passes):
            disque(img, L, H, x * echelle, y * echelle, r * echelle, gomme)
    if rogner:
        lignes = [y for y in range(H) if img[y * L:(y + 1) * L].strip(b"\xff")]
        if lignes:
            x0, x1 = L, 0
            for y in lignes:
                l = img[y * L:(y + 1) * L]
                x0 = min(x0, L - len(l.lstrip(b"\xff")))
                x1 = max(x1, len(l.rstrip(b"\xff")))
            m = 12 * echelle
            x0, x1 = max(0, x0 - m), min(L, x1 + m)
            y0, y1 = max(0, lignes[0] - m), min(H, lignes[-1] + 1 + m)
            img = b"".join(img[y * L + x0:y * L + x1] for y in range(y0, y1))
            L, H = x1 - x0, y1 - y0
    return L, H, img


def png(L, H, img, dpi):
    def bloc(t, d):
        return struct.pack(">I", len(d)) + t + d + struct.pack(">I", zlib.crc32(t + d))
    brut = b"".join(b"\0" + bytes(img[y * L:(y + 1) * L]) for y in range(H))
    ppm = int(round(dpi / 0.0254))
    return (b"\x89PNG\r\n\x1a\n" + bloc(b"IHDR", struct.pack(">IIBBBBB", L, H, 8, 0, 0, 0, 0))
            + bloc(b"pHYs", struct.pack(">IIB", ppm, ppm, 1))
            + bloc(b"IDAT", zlib.compress(brut, 9)) + bloc(b"IEND", b""))


def main():
    a = argparse.ArgumentParser(description="Pages de Notes E60 (.traits) -> PNG haute definition")
    a.add_argument("entrees", nargs="+", help="fichiers .traits ou dossiers")
    a.add_argument("-e", "--echelle", type=int, default=4, choices=range(1, 9))
    a.add_argument("-l", "--lissage", type=int, default=2, choices=range(0, 7))
    a.add_argument("-r", "--rogner", action="store_true")
    a.add_argument("-o", "--sortie")
    o = a.parse_args()
    fichiers = []
    for e in o.entrees:
        if os.path.isdir(e):
            fichiers += sorted(os.path.join(e, n) for n in os.listdir(e) if n.endswith(".traits"))
        else:
            fichiers.append(e)
    code = 0 if fichiers else 1
    for f in fichiers:
        try:
            larg, haut, dpi, traits, complet = lire(f)
        except (OSError, ValueError) as err:
            print("%s : %s" % (f, err), file=sys.stderr)
            code = 1
            continue
        if not complet:
            print("%s : fichier incomplet, %d traits lus" % (f, len(traits)), file=sys.stderr)
        L, H, img = rendre(larg, haut, traits, o.echelle, o.lissage, o.rogner)
        nom = os.path.splitext(os.path.basename(f))[0] + "@%dx.png" % o.echelle
        dossier = o.sortie or os.path.dirname(f) or "."
        os.makedirs(dossier, exist_ok=True)
        with open(os.path.join(dossier, nom), "wb") as s:
            s.write(png(L, H, img, dpi * o.echelle))
        print("%s : %d traits -> %s (%dx%d)" % (f, len(traits), nom, L, H))
    return code


if __name__ == "__main__":
    sys.exit(main())
