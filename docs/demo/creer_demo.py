#!/usr/bin/env python3
"""Cree la carte et le PDF de demonstration de l'affichage direct. Tout est invente et calcule ici : ni photo,
ni lieu, ni personne reels. Il faut Pillow, numpy et reportlab. Usage : python3 creer_demo.py [DOSSIER]"""
import os, sys
import numpy as np
from PIL import Image, ImageDraw, ImageFont, ImageFilter
from reportlab.pdfgen import canvas
from reportlab.lib.units import mm
from reportlab.lib.colors import HexColor
from reportlab.lib.utils import ImageReader, simpleSplit
from reportlab.pdfbase import pdfmetrics
from reportlab.pdfbase.ttfonts import TTFont

DEST = sys.argv[1] if len(sys.argv) > 1 else "."
DJ = "/usr/share/fonts/truetype/dejavu/"
F = lambda n, gras=False: ImageFont.truetype(DJ + ("DejaVuSans-Bold.ttf" if gras else "DejaVuSans.ttf"), n)
TEINTES = ["#fff3d6", "#fbdca0", "#f4b56a", "#e2854a", "#b9503a", "#7a2331"]
CL = {}        # classe de couleur de chaque village, pour que le tableau du PDF dise comme la carte
MOULINS = ["3", "8", "14", "27", "52", "91"]
CLASSES = ["moins de 5", "5 à 10", "10 à 20", "20 à 40", "40 à 80", "plus de 80"]

def bruit(h, l, pas, graine, octaves=5):
    r, s, a = np.random.default_rng(graine), np.zeros((h, l)), 1.0
    for _ in range(octaves):
        g = r.random((max(2, int(h / pas) + 2), max(2, int(l / pas) + 2))).astype("float32")
        s += a * np.asarray(Image.fromarray(g).resize((l, h), Image.BICUBIC)); a /= 2; pas = max(2, pas / 2)
    return (s - s.min()) / (s.max() - s.min())

def carte(l=1800, h=1240):
    y, x = np.mgrid[0:h, 0:l].astype(float)
    d = np.hypot((x - 1010) / 660, (y - 690) / 420)
    ile = d + 0.75 * (bruit(h, l, 330, 4) - 0.5) < 0.86
    r = np.random.default_rng(12); c = []
    while len(c) < 46:                                  # communes : cellules de Voronoi deformees
        px, py = r.uniform(300, 1720), r.uniform(230, 1140)
        if ile[int(py), int(px)] and all(np.hypot(px - a, py - b) > 82 for a, b in c): c.append((px, py))
        elif r.random() < 0.0005: break
    xx, yy = x + 70 * (bruit(h, l, 90, 7) - 0.5), y + 70 * (bruit(h, l, 90, 8) - 0.5)
    lab = np.argmin(np.stack([(xx - a) ** 2 + (yy - b) ** 2 for a, b in c]), 0)
    val = np.array([int(np.clip(6 * (0.5 * a / 1700 + 0.5 * r.random() ** 1.1), 0, 5)) for a, b in c])
    coul = np.array([[int(t[i:i + 2], 16) for i in (1, 3, 5)] for t in TEINTES], "uint8")
    im = np.full((h, l, 3), 255, "uint8"); im[ile] = coul[val[lab]][ile]
    def bord(m):
        b = np.zeros((h, l), bool); b[1:] |= m[1:] != m[:-1]; b[:, 1:] |= m[:, 1:] != m[:, :-1]; return b
    im[bord(lab) & ile] = (110, 90, 80)
    cote = np.asarray(Image.fromarray(bord(ile).astype("uint8") * 255).filter(ImageFilter.MaxFilter(5))) > 0
    im[cote] = (40, 40, 40)
    im = Image.fromarray(im); t = ImageDraw.Draw(im)
    t.text((l / 2, 46), "Moulins à vent de l'île de Brumelune", font=F(46, True), fill="#111111", anchor="mm")
    t.text((l / 2, 102), "nombre par commune, d'après un recensement imaginaire", font=F(28), fill="#333333", anchor="mm")
    t.rectangle((50, 170, 345, 500), outline="#888888", width=2, fill="white")
    t.text((70, 186), "Moulins", font=F(26, True), fill="#111111")
    for i, (a, b) in enumerate(zip(TEINTES, CLASSES)):
        t.rectangle((70, 236 + 42 * i, 122, 264 + 42 * i), fill=a, outline="#555555"); t.text((138, 235 + 42 * i), b, font=F(24), fill="#222222")
    r = np.random.default_rng(3); noms = ["Port-Songe", "Val-Plume", "Roche-Ténue", "Clairbrume", "Les Trois-Lueurs"]; pose = []
    for a, b in sorted(c, key=lambda p: (p[0] * 7 + p[1] * 13) % 101):
        if len(pose) == len(noms): break
        if 520 < a < 1500 and all(abs(a - u) > 330 or abs(b - v) > 110 for u, v in pose):
            n = noms[len(pose)]; pose.append((a, b)); CL[n] = int(val[c.index((a, b))])
            t.ellipse((a - 7, b - 7, a + 7, b + 7), fill="#111111", outline="white", width=2)
            t.text((a, b - 26), n, font=F(27, True), fill="#111111", anchor="mm", stroke_width=5, stroke_fill="white")
    t.line((1690, 260, 1690, 190), fill="#111111", width=5); t.polygon([(1690, 168), (1676, 200), (1704, 200)], fill="#111111")
    t.text((1690, 284), "N", font=F(28, True), fill="#111111", anchor="mm")
    t.rectangle((70, 1120, 200, 1130), fill="#111111"); t.rectangle((200, 1120, 330, 1130), outline="#111111", width=2)
    for i, s in enumerate(("0", "10", "20 lieues")): t.text((70 + 130 * i, 1098), s, font=F(22), fill="#222222", anchor="mm")
    t.text((50, 1200), "Carte fictive : lieux, données et formes inventés pour essayer l'affichage direct sur une liseuse.", font=F(22), fill="#777777", anchor="lm")
    return im

def paysage(l=1500, h=900):
    """fausse photo : ciel, soleil, montagnes dans la brume, lac et sapins"""
    y = np.linspace(0, 1, h)[:, None]; x = np.linspace(0, 1, l)[None]; hz = 0.62
    ciel = np.stack([0.42 + 0.55 * (y / hz), 0.60 + 0.30 * (y / hz), 0.86 + 0.02 * y], -1) * np.ones((h, l, 1))
    nu = np.clip(bruit(h, l, 420, 21, 6) - 0.47, 0, 1)[..., None] * 1.9 * np.clip(1.2 - y / hz, 0, 1)[..., None]
    im = np.clip(ciel, 0, 1) * (1 - nu) + 0.99 * nu
    s = np.exp(-(((x - 0.68) * l / h) ** 2 + (y - 0.27) ** 2) / 0.0021)[..., None]; im = im * (1 - s) + s * np.array([1, 0.97, 0.86])
    r = np.random.default_rng(5); grain = bruit(h, l, 60, 30, 6)
    for k, (base, amp, c) in enumerate([(0.40, 0.17, (0.66, 0.72, 0.80)), (0.49, 0.13, (0.45, 0.53, 0.62)), (0.56, 0.09, (0.25, 0.34, 0.36))]):
        cr = np.zeros(l)
        for o in range(7): f = 1.7 * 1.9 ** o; cr += amp * 0.62 ** o * np.sin(2 * np.pi * (f * x[0] + r.random())) * 0.55
        m = (y > base + cr[None]) & (y < hz + 0.002); omb = (0.80 + 0.45 * (grain - 0.35))[..., None]
        brume = np.clip((y - base) / (hz - base), 0, 1)[..., None] * (0.42 - 0.12 * k)
        im = np.where(m[..., None], (np.array(c) * omb) * (1 - brume) + 0.88 * brume, im)
    n0 = int(hz * h); ref = im[n0 - 1::-1]; n = h - n0
    ref = ref[np.clip((np.arange(n) * 1.35).astype(int), 0, n0 - 1)]
    dx = (9 * np.sin(np.arange(n) ** 1.25 * 0.42) * np.linspace(0.2, 1.6, n)).astype(int)
    ref = np.stack([np.roll(ref[i], dx[i], 0) for i in range(n)])
    im[n0:] = ref * (0.80 - 0.25 * np.linspace(0, 1, n))[:, None, None] + 0.05
    p = Image.fromarray((np.clip(im + (np.random.default_rng(1).normal(0, 0.012, im.shape)), 0, 1) * 255).astype("uint8"))
    t = ImageDraw.Draw(p)
    for sx, sy, ht in [(70, 900, 560), (190, 910, 420), (300, 915, 300), (1330, 905, 380), (1440, 905, 610), (1235, 915, 240)]:
        t.rectangle((sx - ht // 60, sy - ht // 7, sx + ht // 60, sy), fill=(30, 26, 22))
        for e in range(22):
            q = e / 21; la = ht * (0.03 + 0.19 * q) * r.uniform(0.82, 1.12); yy = sy - ht + ht * 0.88 * q; v = int(r.uniform(18, 40))
            t.polygon([(sx, yy - ht * 0.05), (sx - la, yy + ht * 0.055), (sx + la, yy + ht * 0.055)], fill=(v, v + 14, v + 6))
    return p.filter(ImageFilter.GaussianBlur(0.8))

L, H, M = 148 * mm, 210 * mm, 12 * mm      # format fini A5, marge d'imprimeur autour
VERT, OCRE, GRIS = HexColor("#2f5d50"), HexColor("#c98a3a"), HexColor("#8a8a8a")

def document(chemin, photo, plan):
    for n, f in (("T", "DejaVuSans.ttf"), ("G", "DejaVuSans-Bold.ttf"), ("S", "DejaVuSerif.ttf"), ("SG", "DejaVuSerif-Bold.ttf")): pdfmetrics.registerFont(TTFont(n, DJ + f))
    c = canvas.Canvas(chemin, pagesize=(L + 2 * M, H + 2 * M), invariant=1)     # invariant : ni date ni identifiant
    c.setTitle("Carnet de Brumelune (document fictif)"); c.setAuthor("Document de démonstration"); c.setSubject("Essai d'affichage sur liseuse"); c.setCreator("creer_demo.py")
    ph, pl, b = ImageReader(photo), ImageReader(plan), 3 * mm
    def page():
        c.setTrimBox((M, M, M + L, M + H)); c.setBleedBox((M - b, M - b, M + L + b, M + H + b))
        c.setLineWidth(0.4); c.setStrokeColorRGB(0, 0, 0)
        for X in (M, M + L): c.line(X, 0, X, M - b - 1 * mm); c.line(X, H + 2 * M, X, H + M + b + 1 * mm)
        for Y in (M, M + H): c.line(0, Y, M - b - 1 * mm, Y); c.line(L + 2 * M, Y, L + M + b + 1 * mm, Y)
        c.translate(M, M)
    def para(txt, x, y, larg, police="S", t=9.5, inter=13.5, coul=HexColor("#222222")):
        c.setFont(police, t); c.setFillColor(coul)
        for li in simpleSplit(txt, police, t, larg): c.drawString(x, y, li); y -= inter
        return y - 5
    def bandeau(s, y=H - 26 * mm):
        c.setFillColor(VERT); c.roundRect(-b, y, 92 * mm, 13 * mm, 2 * mm, fill=1, stroke=0); c.setFillColorRGB(1, 1, 1); c.setFont("SG", 17); c.drawString(14 * mm, y + 4.2 * mm, s)
    def pied(n): c.setFont("T", 7.5); c.setFillColor(GRIS); c.drawString(14 * mm, 9 * mm, f"{n}"); c.drawRightString(L - 14 * mm, 9 * mm, "Document fictif, créé pour des essais d'affichage")
    # 1 : couverture
    page(); c.saveState(); q = c.beginPath(); q.rect(-b, 72 * mm, L + 2 * b, H - 72 * mm + b); c.clipPath(q, stroke=0); hh = H - 72 * mm + b; c.drawImage(ph, -b - 58 * mm, 72 * mm, hh * 1500 / 900, hh); c.restoreState()
    c.setFillColor(VERT); c.rect(-b, -b, L + 2 * b, 72 * mm + b, fill=1, stroke=0); c.setFillColor(OCRE); c.rect(-b, 72 * mm, L + 2 * b, 2 * mm, fill=1, stroke=0)
    c.setFillColorRGB(1, 1, 1); c.setFont("SG", 27); c.drawString(14 * mm, 50 * mm, "Carnet de"); c.drawString(14 * mm, 38 * mm, "Brumelune"); c.setFont("T", 11); c.drawString(14 * mm, 27 * mm, "Promenades sur une île qui n'existe pas"); c.setFont("T", 8); c.drawString(14 * mm, 12 * mm, "Document fictif, créé pour des essais d'affichage"); c.showPage()
    # 2 : photo et texte
    page(); c.drawImage(ph, -b, H - 82 * mm, L + 2 * b, 82 * mm + b, preserveAspectRatio=False); bandeau("Le lac au matin", H - 88 * mm); y = H - 100 * mm
    for s in ("Au lever du jour, la brume quitte lentement le lac de Clairbrume. Les sapins de la rive apparaissent les premiers, puis les crêtes, et enfin le soleil.",
              "Le sentier fait le tour de l'eau en deux heures. Il est plat, bien balisé, et l'on y croise surtout des hérons. Un banc attend les promeneurs à mi-chemin.",
              "Par temps calme, les montagnes se reflètent si nettement que les habitants de l'île disent avoir deux ciels.",
              "Bien sûr, rien de tout cela n'existe : le paysage a été calculé par un programme, et ce texte n'a d'autre but que d'être lu sur un écran."): y = para(s, 14 * mm, y, L - 28 * mm)
    pied(2); c.showPage()
    # 3 : carte et tableau
    page(); bandeau("L'île en chiffres"); la = L - 20 * mm; c.drawImage(pl, 10 * mm, H - 30 * mm - la * 1240 / 1800, la, la * 1240 / 1800); y = H - 36 * mm - la * 1240 / 1800
    m = lambda v: MOULINS[CL[v]]
    lignes = [("Village", "Habitants", "Moulins", "Altitude"), ("Port-Songe", "1 204", m("Port-Songe"), "4 m"), ("Val-Plume", "312", m("Val-Plume"), "118 m"), ("Clairbrume", "540", m("Clairbrume"), "265 m"), ("Roche-Ténue", "95", m("Roche-Ténue"), "702 m"), ("Les Trois-Lueurs", "228", m("Les Trois-Lueurs"), "340 m")]
    for i, li in enumerate(lignes):
        yy = y - 7 * mm * (i + 1)
        c.setFillColor(OCRE if i == 0 else HexColor("#f1ece2" if i % 2 else "#ffffff")); c.rect(14 * mm, yy, L - 28 * mm, 7 * mm, fill=1, stroke=0)
        c.setFillColorRGB(0.1, 0.1, 0.1); c.setFont("G" if i == 0 else "T", 9); c.drawString(17 * mm, yy + 2.2 * mm, li[0])
        for k, v in enumerate(li[1:]): c.drawRightString((74 + 28 * k) * mm, yy + 2.2 * mm, v)
    pied(3); c.showPage()
    # 4 : mire de lisibilite
    page(); bandeau("Mire de lecture"); y = H - 36 * mm
    for i in range(16):
        g = i / 15; lx = (L - 28 * mm) / 16; c.setFillColorRGB(g, g, g); c.setStrokeColor(GRIS); c.setLineWidth(0.3); c.rect(14 * mm + i * lx, y - 14 * mm, lx, 14 * mm, fill=1, stroke=1); c.setFillColorRGB(0, 0, 0); c.setFont("T", 7); c.drawCentredString(14 * mm + (i + 0.5) * lx, y - 18 * mm, str(i))
    c.drawImage(ph, 14 * mm, y - 62 * mm, 60 * mm, 36 * mm)
    n = 120
    for i in range(n): g = i / (n - 1); c.setFillColorRGB(g, g, g); c.rect(80 * mm + i * 54 * mm / n, y - 62 * mm, 54 * mm / n + 0.3, 36 * mm, fill=1, stroke=0)
    c.setFont("T", 7); c.setFillColor(GRIS); c.drawString(14 * mm, y - 66 * mm, "image calculée"); c.drawString(80 * mm, y - 66 * mm, "dégradé continu"); y -= 76 * mm
    for t in (6, 7, 8, 9, 10, 12): c.setFillColorRGB(0, 0, 0); c.setFont("S", t); c.drawString(14 * mm, y, f"{t} points : voix ambiguë d'un cœur, 0123456789"); y -= t * 1.25 + 4
    y -= 4
    for g in (0, 90, 130, 165, 195): c.setFillColorRGB(g / 255, g / 255, g / 255); c.setFont("T", 9); c.drawString(14 * mm, y, f"Texte en gris {g} sur 255 : reste-t-il lisible ?"); y -= 14
    pied(4); c.showPage(); c.save()

if __name__ == "__main__":
    os.makedirs(DEST, exist_ok=True); p = lambda n: os.path.join(DEST, n); k = carte(); k.save(p("carte_fictive.png"), optimize=True)
    a = paysage(); a.save(p("paysage_fictif.jpg"), quality=88); document(p("carnet_fictif.pdf"), a, k)
