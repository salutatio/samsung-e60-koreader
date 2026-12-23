"""Fabrique des documents d'essai réalistes : carte en aplats, « photo » de synthèse, PDF d'imprimeur, textes gris."""
import io, os
import numpy as np
from PIL import Image, ImageDraw, ImageFilter, ImageFont
from reportlab.lib.utils import ImageReader
from reportlab.pdfgen import canvas
POLICE = "/usr/share/fonts/truetype/liberation/LiberationSans-Regular.ttf"
VRAIES = os.path.join(os.path.dirname(os.path.abspath(__file__)), "../../docs/photos/")   # photos du dépôt, lues sur place

def bruit(h, l, pas, g):   # nuages lisses : bruit agrandi en bicubique
    r = np.random.default_rng(g); a = Image.fromarray(r.random((h // pas + 3, l // pas + 3)).astype(np.float32), "F")
    return np.asarray(a.resize((l, h), Image.BICUBIC))
def paysage(l, h, g=1):
    """Paysage de synthèse : ciel dégradé et nuages, crêtes, prairie texturée, soleil, grain de capteur."""
    y, x = np.mgrid[0:h, 0:l]; v = y / h
    a = 235 - 110 * v + 45 * (bruit(h, l, max(4, l // 6), g) + .5 * bruit(h, l, max(3, l // 14), g + 1) - .75)
    for k in range(3):
        crete = h * (.42 + .13 * k) - h * .16 * (bruit(1 + 4 * 8, l, max(4, l // (4 + 3 * k)), g + 5 + k)[3] - .3)
        t = 150 - 45 * k + 55 * (bruit(h, l, max(3, l // 40), g + 9 + k) - .5) * (1 + k) + 25 * (y - crete) / h
        a = np.where(y > crete, t, a)
    a += 40 * np.exp(-((x - .75 * l) ** 2 + (y - .18 * h) ** 2) / (.004 * l * l)) + np.random.default_rng(g).normal(0, 2.5, (h, l))
    return Image.fromarray(a.clip(0, 255).astype(np.uint8), "L")
def carte(l=1200, h=1600, g=3):
    """Carte en aplats : mer, terres, forêts, lacs, routes, courbes, noms."""
    a = bruit(h, l, l // 5, g) + .4 * bruit(h, l, l // 12, g + 1); m = np.full((h, l), 178, np.uint8)
    for seuil, ton in ((.55, 236), (.75, 214), (.95, 192)): m[a > seuil] = ton
    f = bruit(h, l, l // 9, g + 2); m[(f > .78) & (a > .6)] = 160
    im = Image.fromarray(m, "L"); d = ImageDraw.Draw(im); r = np.random.default_rng(g); P = lambda t: ImageFont.truetype(POLICE, t, layout_engine=ImageFont.Layout.BASIC)
    for k in range(9):
        p = np.cumsum(np.vstack([r.integers(0, [l, h]), r.normal(0, l / 14, (14, 2)) + r.normal(0, l / 25, 2)]), 0); p = [tuple(q) for q in p]
        d.line(p, fill=90, width=9 if k < 3 else 5, joint="curve"); d.line(p, fill=255 if k < 3 else 240, width=5 if k < 3 else 2, joint="curve")
    for k in range(26):
        x, y = r.integers(20, l - 160), r.integers(20, h - 50); t = [20, 26, 36][k % 3]
        d.ellipse([x - 12, y + 8, x - 4, y + 16], fill=0); d.text((x, y), ["Port-Songe", "Clairbrume", "Val-Plume", "Forêt", "Roche-Ténue"][k % 5], font=P(t), fill=20)
    d.rectangle([40, h - 200, 420, h - 40], fill=255, outline=0, width=3)
    for k, t in enumerate((236, 214, 192, 160, 178)): d.rectangle([60 + 70 * k, h - 110, 115 + 70 * k, h - 70], fill=t, outline=0)
    d.text((60, h - 175), "Légende", font=P(32), fill=0); return im
def jpeg(im, q):
    b = io.BytesIO(); im.save(b, "JPEG", quality=q); return Image.open(io.BytesIO(b.getvalue()))
def png(im):
    b = io.BytesIO(); im.save(b, "PNG"); return ImageReader(io.BytesIO(b.getvalue()))
TEXTE = "Le relief de la côte se lit d'abord dans les courbes, puis dans la couleur des champs. Au printemps, la lumière rase du matin allonge les ombres et donne à chaque muret l'épaisseur d'un trait de plume. ".split()
def colonne(c, x, y, l, n, taille=9.5, gris=0, debut=0, police="Times-Roman"):
    c.setFont(police, taille); c.setFillGray(gris); k = debut
    for _ in range(n):
        s = ""
        while c.stringWidth(s + TEXTE[k % len(TEXTE)], police, taille) < l: s += TEXTE[k % len(TEXTE)] + " "; k += 1
        c.drawString(x, y, s.strip()); y -= taille * 1.32
    return k
def traits(c, x0, y0, x1, y1, ecart=8.5, long=14, ep=.25):
    c.setStrokeGray(0); c.setLineWidth(ep)
    for x, s in ((x0, -1), (x1, 1)):
        for y, t in ((y0, -1), (y1, 1)): c.line(x + s * ecart, y, x + s * (ecart + long), y); c.line(x, y + t * ecart, x, y + t * (ecart + long))
def magazine(ch, trim=True, photo=None, pages=2, taille=(420, 595), bord=30, marques=True, mire=False, carte_png=True):
    """PDF d'imprimeur : fond perdu de 8,5 points, traits de coupe, page 1 mixte photo et texte, page 2 texte, tableau et aplats."""
    l, h = taille; L, H = l + 2 * bord, h + 2 * bord; c = canvas.Canvas(ch, pagesize=(L, H), pageCompression=1); x0, y0, x1, y1 = bord, bord, bord + l, bord + h
    ph = photo or paysage(1400, 900)
    for n in range(pages):
        if trim is True: c.setTrimBox((x0, y0, x1, y1)); c.setBleedBox((x0 - 8.5, y0 - 8.5, x1 + 8.5, y1 + 8.5))
        elif trim: c.setTrimBox(trim)
        if n % 2 == 0:
            c.drawImage(png(ph), x0 - 8.5, y1 - .42 * h, l + 17, .42 * h + 8.5)
            c.setFillGray(.15); c.setFont("Helvetica-Bold", 24); c.drawString(x0 + 34, y1 - .42 * h - 38, "Le dessin de la côte")
            k = colonne(c, x0 + 34, y1 - .42 * h - 62, l / 2 - 44, 17); colonne(c, x0 + l / 2 + 6, y1 - .42 * h - 62, l / 2 - 44, 17, debut=k)
        else:
            c.setFillGray(.87); c.rect(x0 - 8.5, y1 - 90, l + 17, 98.5, stroke=0, fill=1); c.setFillGray(0); c.setFont("Helvetica-Bold", 22); c.drawString(x0 + 34, y1 - 55, "Repères")
            colonne(c, x0 + 34, y1 - 115, l - 68, 14)
            for i in range(6):
                c.setFillGray((.92, 1)[i % 2]); c.rect(x0 + 34, y1 - 330 - 18 * i, l - 68, 18, stroke=0, fill=1); c.setFillGray(.1); c.setFont("Helvetica", 9); c.drawString(x0 + 40, y1 - 324 - 18 * i, "Ligne %d" % (i + 1)); c.drawRightString(x1 - 40, y1 - 324 - 18 * i, "%d km" % (37 * i + 12))
            for i, t in enumerate((.2, .45, .7)): c.setFillGray(t); c.rect(x0 + 60 + 90 * i, y0 + 40, 60, 40 + 30 * i, stroke=0, fill=1)
        c.setFillGray(0); c.setFont("Helvetica", 8); c.drawCentredString((x0 + x1) / 2, y0 + 18, str(n + 1))
        if marques: traits(c, x0, y0, x1, y1)
        if mire: c.setFont("Helvetica", 6); c.drawString(x0 + 60, y0 - 22, "magazine_v3.indd   %d   12/03/26" % (n + 1))
        c.showPage()
    c.save()
def gris_pales(ch):
    """Page de brochure moderne : textes fins en gris clair, encadré, filets."""
    c = canvas.Canvas(ch, pagesize=(420, 560)); c.setFillGray(.55); c.setFont("Helvetica", 26); c.drawString(40, 500, "Notre démarche")
    colonne(c, 40, 470, 340, 10, 10, .62, police="Helvetica"); c.setFillGray(.93); c.rect(40, 200, 340, 120, stroke=0, fill=1); colonne(c, 52, 300, 316, 7, 10, .58, 30, "Helvetica")
    c.setStrokeGray(.75); c.setLineWidth(.5); c.line(40, 180, 380, 180); colonne(c, 40, 165, 340, 4, 8, .7, 5, "Helvetica")
    c.setFillGray(.2); c.rect(40, 40, 340, 60, stroke=0, fill=1); c.setFillGray(1); c.setFont("Helvetica", 11); c.drawString(52, 66, "Texte blanc et fin sur fond sombre : il doit rester lisible."); c.save()
