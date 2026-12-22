#!/usr/bin/env python3
"""test_notes.py : essais de notes_e60 (binaire ARM sous qemu-arm) sur PC.
Ecran = fichier de 240000 octets ; ioctl simules et journalises par le programme (variables
NOTES_E60_*) ; "panneau" = ce que l'ecran montrerait (seules les zones rafraichies y arrivent) ;
stylet = FIFO alimentee comme par tsp2ev ; boutons = FIFO.
Usage : python3 test_notes.py [-k] [cas...]   (-k : garder le dossier de travail)
Construire d'abord : sh src/notes_e60/build.sh. APERCU=fichier.png garde l'apercu du cas "apercu".
Dossier de travail : SIM_DIR (defaut /tmp/e60_notes_test). Le cas disque_plein demande root.
"""
import math, os, random, shutil, signal, struct, subprocess, sys, time
from PIL import Image, ImageChops

ICI = os.path.dirname(os.path.abspath(__file__))
DEPOT = os.path.dirname(os.path.dirname(ICI))
BIN = os.environ.get("NOTES_BIN", os.path.join(DEPOT, "src", "notes_e60", "notes_e60"))
QEMU = os.environ.get("QEMU", "qemu-arm")
BASE = os.environ.get("SIM_DIR", "/tmp/e60_notes_test")
sys.path.insert(0, os.path.join(DEPOT, "tools"))
sys.dont_write_bytecode = True
import traits2png

BARRE = 56
FIN, MOYEN, EPAIS, LARGE, GOMME, ANNULER, PREC, PAGE, SUIV, NOUV, EFFACER, QUITTER = range(12)
OUI, NON = (190, 428), (410, 428)
K_RETOUR, K_SUIV, K_PREC, K_MENU = 3, 11, 19, 25
FULL, PART, SMOOTH, FASTEST = 0, 1, 2, 3

echecs = []
SESSIONS = []
def ok(cond, quoi):
    print("   %s : %s" % ("ok   " if cond else "ECHEC", quoi))
    if not cond: echecs.append(quoi)
    return cond


class Session:
    def __init__(self, nom, args=(), dossier=None, lent=False, avant=None):
        self.d = os.path.join(BASE, nom)
        os.makedirs(self.d, exist_ok=True)
        self.notes = dossier or os.path.join(self.d, "Notes_E60")
        self.f = {k: os.path.join(self.d, k) for k in ("fb", "panneau", "ioctls", "stylet", "touches", "log")}
        for k in ("fb", "panneau"):
            open(self.f[k], "wb").write(b"\x5a" * 240000)
        for k in ("stylet", "touches"):
            if not os.path.exists(self.f[k]): os.mkfifo(self.f[k])
        open(self.f["ioctls"], "w").close()
        env = dict(os.environ, NOTES_E60_FB=self.f["fb"], NOTES_E60_PANNEAU=self.f["panneau"],
                   NOTES_E60_IOCTLS=self.f["ioctls"], NOTES_E60_EVENT=self.f["touches"])
        if lent: env["NOTES_E60_SIM_LENT"] = "1"
        self.s = os.open(self.f["stylet"], os.O_RDWR | os.O_NONBLOCK)
        self.t = os.open(self.f["touches"], os.O_RDWR | os.O_NONBLOCK)
        self.log0 = os.path.getsize(self.f["log"]) if os.path.exists(self.f["log"]) else 0
        self.p = subprocess.Popen([QEMU, BIN, "--fifo", self.f["stylet"], "--dossier", self.notes] + list(args),
                                  env=env, stderr=open(self.f["log"], "a"), stdin=subprocess.DEVNULL, preexec_fn=avant)
        SESSIONS.append(self.p)
        self.e = (None, None, 0)
        self.attendre(lambda: len(self.ioctls()) >= 1 or self.p.poll() is not None, 8)
        time.sleep(0.1)

    # --- entrees
    def ev(self, liste):
        t = time.clock_gettime(time.CLOCK_MONOTONIC)
        b = b"".join(struct.pack("<IIHHi", int(t), int(t % 1 * 1e6), *e) for e in liste)
        for _ in range(500):
            try: os.write(self.s, b); return
            except BlockingIOError: time.sleep(0.01)
        raise RuntimeError("FIFO pleine")
    def pt(self, x, y, p):
        x, y = min(599, max(0, int(round(x)))), min(799, max(0, int(round(y))))
        l = []
        if p == 0: l = [(3, 24, 0)]
        else:
            neuf = self.e[2] == 0
            if neuf or x != self.e[0]: l.append((3, 0, x))
            if neuf or y != self.e[1]: l.append((3, 1, y))
            if neuf or p != self.e[2]: l.append((3, 24, p))
        self.e = (x, y, p)
        return l + [(0, 0, 0)] if l else []
    def lever(self): self.ev(self.pt(self.e[0], self.e[1], 0))
    def trait(self, pts, hz=200, lot=3, lever=True):
        """pts (x, y, p) envoyes par lots de "lot" points (comme les lectures de tsp2ev toutes les 15 ms)"""
        t0 = time.time()
        for i in range(0, len(pts), lot):
            l = [e for q in pts[i:i + lot] for e in self.pt(*q)]
            if l: self.ev(l)
            if hz: time.sleep(max(0, t0 + (i + lot) / hz - time.time()))
        if lever: self.lever()
    def toucher(self, x, y, pause=0.12):
        self.ev(self.pt(x, y, 300)); time.sleep(0.02); self.lever(); time.sleep(pause)
    def case(self, i, pause=0.12): self.toucher(i * 50 + 25, 25, pause)
    def bouton(self, code, pause=0.25):
        os.write(self.t, struct.pack("<IIHHi", 0, 0, 1, code, 1) + struct.pack("<IIHHi", 0, 0, 1, code, 0))
        time.sleep(pause)
    # --- observations
    def attendre(self, c, n=6):
        fin = time.time() + n
        while time.time() < fin:
            if c(): return True
            time.sleep(0.03)
        return False
    def log(self):
        with open(self.f["log"], encoding="utf-8") as f: f.seek(self.log0); return f.read()
    def ioctls(self): return [tuple(map(int, l.split())) for l in open(self.f["ioctls"]).read().splitlines()]
    def image(self, k="fb"): return image(open(self.f[k], "rb").read())
    def page(self, k="fb"): return self.image(k).crop((0, BARRE, 600, 800))
    def png(self, n): return os.path.join(self.notes, "page-%04d.png" % n)
    def traits(self, n): return os.path.join(self.notes, "page-%04d.traits" % n)
    def lus(self, n): return traits2png.lire(self.traits(n))
    def repos(self, s=0.75): time.sleep(s)
    def sauve(self): return self.attendre(lambda: self.log().count(" enregistree (") > self.nsauve) if hasattr(self, "nsauve") else None
    def fermer(self, sig=signal.SIGTERM):
        if self.p.poll() is None: self.p.send_signal(sig)
        return self.attente()
    def attente(self, n=10):
        try: r = self.p.wait(n)
        except subprocess.TimeoutExpired: self.p.kill(); self.p.wait(); r = "bloque"
        os.close(self.s); os.close(self.t)
        return r


def image(b):
    assert len(b) == 240000
    return Image.frombytes("L", (600, 800), bytes(v for o in b for v in ((o >> 4) * 17, (o & 15) * 17)))
def egales(a, b): return a.size == b.size and ImageChops.difference(a.convert("L"), b.convert("L")).getbbox() is None
def noirs(im): return im.histogram()[0]
def ouvrir_png(p):
    im = Image.open(p); im.load(); Image.open(p).verify()
    return im
def binaire(im): return set(v for v, n in enumerate(im.histogram()) if n) <= {0, 255}

# --- traits simules
def ligne(x0, y0, x1, y1, n, p=400, p1=None):
    p1 = p if p1 is None else p1
    return [(x0 + (x1 - x0) * i / (n - 1), y0 + (y1 - y0) * i / (n - 1), int(p + (p1 - p) * i / (n - 1))) for i in range(n)]
def boucles(x, y, n=200, l=400, h=25, tours=9, p=450):
    return [(x + l * i / n + 14 * math.cos(2 * math.pi * tours * i / n), y + h * math.sin(2 * math.pi * tours * i / n),
             int(p + 250 * math.sin(2 * math.pi * tours * i / n + 1))) for i in range(n)]

LETTRES = {     # points de passage, hauteur d'x = 1, y vers le bas, ligne de base = 0
    "N": [[(0, 0), (.05, -.9), (.1, -1.8), (.4, -1), (.9, 0), (.95, -.9), (1, -1.9)], 1.2],
    "o": [[(.55, -.95), (.2, -.95), (0, -.5), (.2, 0), (.55, -.05), (.7, -.5), (.5, -.95), (.65, -.8), (.95, -.85)], .9],
    "n": [[(0, -.9), (.08, -.5), (.08, 0), (.12, -.6), (.4, -.95), (.55, -.6), (.55, -.1), (.75, -.1)], .8],
    "t": [[(0, -.7), (.25, -1.7), (.2, -.8), (.25, -.05), (.55, -.1)], .5],
    "e": [[(0, -.4), (.4, -.5), (.5, -.85), (.25, -1), (.02, -.55), (.15, -.05), (.45, 0), (.7, -.25)], .7],
    "s": [[(.5, -.9), (.2, -1), (.1, -.7), (.45, -.4), (.4, -.02), (.05, -.05)], .65],
    "E": [[(.7, -1.75), (.2, -1.8), (.05, -1.3), (.45, -1), (.05, -.6), (.1, -.05), (.75, -.1)], .95],
    "6": [[(.6, -1.8), (.15, -1.1), (.05, -.4), (.35, 0), (.65, -.4), (.4, -.8), (.1, -.5)], .85],
    "0": [[(.4, -1.8), (.05, -1.1), (.1, -.3), (.4, 0), (.7, -.6), (.65, -1.4), (.4, -1.8)], .9],
}
def lisse(q, n=14):
    r = []
    for i in range(len(q) - 1):
        a, b, c, d = q[max(0, i - 1)], q[i], q[i + 1], q[min(len(q) - 1, i + 2)]
        for k in range(n):
            u = k / n
            r.append(tuple(.5 * (2 * b[j] + (c[j] - a[j]) * u + (2 * a[j] - 5 * b[j] + 4 * c[j] - d[j]) * u * u
                                 + (3 * b[j] - a[j] - 3 * c[j] + d[j]) * u ** 3) for j in (0, 1)))
    return r + [q[-1]]
def ecrire(s, texte, x, y, h):
    for c in texte:
        if c == " ": x += h * .7; continue
        q, l = LETTRES[c]
        pts = lisse(q)
        n = len(pts)
        s.trait([(x + a * h + random.uniform(-.3, .3), y + b * h, int(250 + 450 * math.sin(math.pi * (i + 1) / (n + 1)))) for i, (a, b) in enumerate(pts)], hz=400)
        if c == "t": s.trait(ligne(x - .15 * h, y - 1.15 * h, x + .5 * h, y - 1.2 * h, 12, 350), hz=400)
        x += l * h
    return x

# ============================== cas ==============================
def cas_ecriture():
    """vitesses, pressions, tailles ; ecran = panneau = PNG ; relecture identique"""
    s = Session("ecriture")
    for i, (lab, hz) in enumerate((("rapide", 200), ("normale", 200))):
        s.trait(boucles(60, 120 + 70 * i, 60 if i == 0 else 260), hz)
    s.trait(ligne(50, 250, 90, 262, 150, 300), 200)                         # tres lent (repete des pixels)
    for i, t in enumerate((FIN, MOYEN, EPAIS, LARGE)):
        s.case(t); s.trait(ligne(50, 300 + 40 * i, 550, 320 + 40 * i, 60, 1, 1023), 200)
    s.case(FIN); s.trait([(300, 600, 500)] * 1, 200)                        # point isole
    s.trait(ligne(2, 500, 598, 798, 5, 800), 200)                           # tres rapide : 150 px entre points
    s.trait(ligne(300, 500, 300, 5, 40, 500), 200)                          # deborde sur la barre
    s.repos()
    fb, pan = s.image(), s.image("panneau")
    ok(egales(fb, pan), "tout ce qui est dessine est affiche (panneau = framebuffer)")
    ok(binaire(fb), "noir et blanc purs (onde DU)")
    io = s.ioctls()
    ok(io[0][1:] == (FULL, 0, 0, 0, 600, 800), "un seul rafraichissement complet, au demarrage")
    ok(all(i[1:3] == (FASTEST, 1) for i in io[1:]), "ecriture : ePART_FASTEST asynchrone seulement (%d)" % (len(io) - 1))
    ok(all(i[3] % 8 == 0 and i[5] % 8 == 0 and i[3] + i[5] <= 600 and i[4] + i[6] <= 800 for i in io), "rectangles alignes et dans l'ecran")
    dt = [b[0] - a[0] for a, b in zip(io[1:], io[2:])]
    ok(min(dt) >= 29, "environ 30 ms ou plus entre deux ioctl (min %d)" % min(dt))
    larg = []
    im = s.page()
    for y0 in (300, 340, 380, 420):      # epaisseur au debut (pression faible) et a la fin (forte)
        def ep(x): return sum(im.getpixel((x, y)) == 0 for y in range(y0 - BARRE - 12, y0 - BARRE + 36))
        larg.append((ep(80), ep(535)))
    ok(all(a <= b for a, b in larg) and [b for _, b in larg] == sorted(set(b for _, b in larg)), "epaisseurs selon taille et pression : %s" % larg)
    ok(s.attendre(lambda: os.path.exists(s.png(1)), 5), "enregistrement automatique apres repos")
    png = ouvrir_png(s.png(1))
    ok(png.size == (600, 744) and png.mode == "L", "PNG lisible : %s %s, %d octets" % (png.size, png.mode, os.path.getsize(s.png(1))))
    ok(egales(png.convert("L"), s.page()), "PNG identique a l'ecran")
    l = s.lus(1)
    ok(l[4] and len(l[3]) == 10, "fichier vectoriel complet (10 traits, lus %d)" % len(l[3]))
    ok(len(l[3][2][2]) > 40 and l[3][9][2][-1][1] == 0, "points et bornes corrects")
    ok(s.fermer() == 0, "SIGTERM : sortie propre")
    s2 = Session("ecriture")
    ok(egales(s2.page(), png.convert("L")), "page rouverte : dessin identique au pixel pres")
    s2.trait(ligne(100, 700, 200, 700, 20)); s2.repos()
    ok(s2.fermer() == 0 and len(s2.lus(1)[3]) == 11, "page existante continuee")
    print("      " + "\n      ".join(l for l in s2.log().splitlines() if "ioctl" in l))

def cas_precision():
    """aucun point perdu : tous les points envoyes sont dans le fichier"""
    s = Session("precision")
    env = [(100 + i, 300 + (i * 7) % 90, 200 + i) for i in range(400)]
    s.trait(env, 1000, 5); s.repos(.3)
    s.trait(env, 0, 50)                 # rafale (retard accumule)
    s.repos(.3); s.fermer()
    t = s.lus(1)[3]
    ok(len(t) == 2 and all([(x, y + BARRE, p) for x, y, p, _ in q[2]] == env for q in t), "2 x 400 points intacts")
    ts = [q[3] for q in t[0][2]]
    ok(ts == sorted(ts) and 300 < ts[-1] < 900, "instants croissants (%d ms)" % ts[-1])

def cas_lent():
    """ioctl bloquants simules : rien n'est perdu quelle que soit la strategie"""
    for st, typ, asy in (("rapide", FASTEST, 1), ("direct", FASTEST, 0), ("doux", SMOOTH, 0), ("gris", PART, 0)):
        s = Session("lent_" + st, ["--strategie", st], lent=True)
        time.sleep(1.3)
        n0 = len(s.ioctls())
        a = boucles(60, 200, 300); b = boucles(60, 400, 300)
        s.trait(a); s.trait(b); time.sleep(1.9)
        io = s.ioctls()[n0:]
        ok(all(i[1:3] == (typ, asy) for i in io) and egales(s.image(), s.image("panneau")), "%s : %d rafraichissements, ecran complet" % (st, len(io)))
        s.bouton(K_MENU, 0)             # rafraichissement complet pendant lequel on ecrit
        s.trait(ligne(100, 600, 400, 640, 160))
        time.sleep(1.9); s.fermer()
        t = s.lus(1)[3]
        ok([len(q[2]) for q in t] == [300, 300, 160], "%s : points intacts, meme pendant un eFULL (%s)" % (st, [len(q[2]) for q in t]))
        print("      " + "\n      ".join(l.split("notes_e60: ")[1] for l in s.log().splitlines() if "min/moy" in l))

def cas_relachement():
    """relachements perdus et point aberrant"""
    s = Session("relachement")
    s.trait(ligne(100, 200, 200, 200, 30), lever=False)
    s.ev([(3, 24, 0), (0, 0, 0)] + s.pt(400, 500, 300)); s.e = (400, 500, 300)      # tsp2ev : relache puis reprend
    s.trait(ligne(400, 500, 450, 520, 20), lever=False)
    time.sleep(.8)                      # tsp2ev muet : leve par notes_e60
    s.e = (0, 0, 0)
    s.trait(ligne(100, 600, 200, 600, 30)[:15] + [(580, 90, 300)] + ligne(100, 600, 200, 600, 30)[15:])
    s.repos(); im = s.page()
    ok(noirs(im.crop((210, 100, 390, 500))) == 0, "aucune ligne parasite entre deux traits")
    ok(noirs(im.crop((300, 0, 600, 200))) == 0, "point aberrant isole ignore")
    s.fermer()
    ok(len(s.lus(1)[3]) == 3, "3 traits distincts")

def cas_gomme():
    s = Session("gomme")
    s.case(LARGE)
    for y in range(200, 420, 20): s.trait(ligne(100, y, 500, y, 40, 600), 1000)
    s.case(GOMME); s.trait(ligne(300, 180, 300, 440, 60)); s.repos()
    im = s.page()
    ok(noirs(im.crop((290, 130, 310, 380))) == 0 and noirs(im.crop((150, 130, 170, 380))) > 0, "gomme a l'ecran")
    a = noirs(im); s.case(GOMME); s.trait(ligne(400, 180, 400, 440, 60)); s.repos()
    ok(noirs(s.page().crop((379, 130, 421, 380))) == 0, "grande gomme (second appui)")
    s.case(ANNULER); s.repos()
    ok(egales(s.page(), im), "annuler le coup de gomme")
    s.case(MOYEN)
    s.ev([(1, 0x141, 1)]); s.trait(ligne(200, 180, 200, 440, 60)); s.ev([(1, 0x141, 0)])
    s.trait(ligne(200, 500, 300, 500, 20)); s.repos()
    ok(noirs(s.page().crop((195, 130, 205, 380))) == 0 and noirs(s.page().crop((200, 430, 300, 460))) > 0, "gomme physique (BTN_TOOL_RUBBER) puis plume")
    ok(egales(s.image(), s.image("panneau")), "panneau = framebuffer apres gomme")
    # gommage immediat d'un trait frais : une passe de rattrapage doit suivre
    n = len(s.ioctls()); s.case(GOMME, 0); s.trait(ligne(200, 500, 300, 500, 10)); time.sleep(1)
    io = s.ioctls()[n:]
    u = [min(i[3] for i in io[:-1]), min(i[4] for i in io[:-1])]
    ok(io[-1][3] == u[0] and io[-1][4] == u[1] and io[-1][0] - io[-2][0] >= 400, "passe de rattrapage apres repos (zone %s)" % (io[-1][3:],))
    ecr = s.page(); s.fermer()
    ok(egales(ouvrir_png(s.png(1)).convert("L"), ecr), "PNG identique a l'ecran")
    ok([t[0] for t in s.lus(1)[3]].count(1) == 3, "coups de gomme conserves dans le fichier")

def cas_annuler():
    s = Session("annuler")
    vues = [s.page()]
    for i in range(5):
        s.trait(boucles(60, 150 + 90 * i, 100), 1000); s.repos(.15); vues.append(s.page())
    juste = True
    for i in range(4, -1, -1):
        s.case(ANNULER); juste &= egales(s.page(), vues[i])
    ok(juste, "5 annulations : chaque etat retrouve exactement")
    s.case(ANNULER); time.sleep(.1)
    ok("Rien à annuler" in s.log(), "annuler sur page vide : message")
    time.sleep(2.3); ok(noirs(s.page()) == 0, "message efface ensuite")
    s.trait(boucles(60, 300, 100), 1000); s.repos(.2); v = s.page()
    s.case(EFFACER, .3); ok(noirs(s.page()) > noirs(v), "confirmation affichee")
    s.toucher(*NON, .3); ok(egales(s.page(), v), "Garder : rien n'est efface")
    s.case(EFFACER, .3); s.trait(ligne(100, 600, 500, 700, 30), 1000)
    s.case(NOUV); s.bouton(K_SUIV)
    s.toucher(*NON, .3); ok(egales(s.page(), v), "fenetre ouverte : ni trait, ni outil, ni page")
    s.case(EFFACER, .3); s.toucher(*OUI, .3); ok(noirs(s.page()) == 0, "Effacer : page blanche")
    s.case(ANNULER, .3); ok(egales(s.page(), v), "annuler l'effacement")
    s.case(EFFACER, .3); s.toucher(*OUI, .3); s.repos()
    ok(egales(s.image(), s.image("panneau")), "panneau = framebuffer")
    s.fermer(); ok(s.lus(1)[3] == [] and noirs(ouvrir_png(s.png(1)).convert("L")) == 0, "page effacee enregistree vide")

def cas_pages():
    s = Session("pages"); v = {}
    for n in range(1, 4):
        s.trait(boucles(60, 100 + 100 * n, 80 * n), 1000); s.repos(.2); v[n] = s.page()
        if n < 3: s.case(NOUV, .5)
    ok(os.path.exists(s.png(1)) and os.path.exists(s.png(2)) and not os.path.exists(s.png(3)), "page enregistree en la quittant")
    s.bouton(K_PREC, .6); ok(egales(s.page(), v[2]), "bouton Prev")
    s.case(PREC, .6); ok(egales(s.page(), v[1]), "case Prec.")
    s.case(PREC, .3); ok("Première page" in s.log(), "deja a la premiere")
    s.bouton(K_SUIV, .6); s.case(SUIV, .6); ok(egales(s.page(), v[3]), "bouton Next puis case Suiv.")
    s.bouton(K_SUIV, .3); ok("Dernière page" in s.log(), "deja a la derniere")
    pleins = [i for i in s.ioctls() if i[1] == FULL]
    ok(len(pleins) == 7, "un rafraichissement complet par changement de page (%d)" % len(pleins))
    s.case(PAGE, .4); s.bouton(K_MENU, .4)
    ok(len([i for i in s.ioctls() if i[1] == FULL]) == 9, "rafraichissement a la demande (case Page, bouton Menu)")
    s.case(NOUV, .5); s.bouton(K_PREC, .5); s.case(NOUV, .5); s.case(NOUV, .3)
    ok("déjà vide" in s.log(), "pas de pages vides en serie")
    s.trait(ligne(100, 300, 300, 300, 20), lever=False); s.bouton(K_PREC, .5)
    s.trait(ligne(300, 300, 300, 600, 20)); s.repos(.2)
    ok(egales(s.page(), v[3]), "changement de page stylet pose : le trait ne deborde pas")
    s.bouton(K_RETOUR, .1); ok(s.attente() == 0, "bouton Retour : quitter")
    ok(sorted(os.listdir(s.notes)) == ["page-%04d.%s" % (n, e) for n in range(1, 5) for e in ("png", "traits")], "noms triables, rien d'autre")
    ok(egales(ouvrir_png(s.png(3)).convert("L"), v[3]) and egales(ouvrir_png(s.png(1)).convert("L"), v[1]), "pages intactes")
    os.unlink(s.png(2)); os.unlink(s.traits(2))
    s = Session("pages"); s.bouton(K_PREC, .5); s.bouton(K_PREC, .5)
    ok(egales(s.page(), v[1]), "page supprimee par USB : numerotation a trous acceptee")
    s.case(QUITTER, .1); ok(s.attente() == 0, "case Quitter")

def cas_sigterm():
    s = Session("sigterm")
    s.trait(boucles(60, 300, 100), 1000, lever=False); s.fermer()
    l = s.lus(1); ok(s.p.returncode == 0 and l[4] and len(l[3]) == 1 and len(l[3][0][2]) == 100, "SIGTERM en plein trait : trait enregistre")
    ok(s.ioctls()[-1][1:3] == (FULL, 0), "dernier affichage synchrone")

def cas_brutal():
    s = Session("brutal")
    s.trait(boucles(60, 200, 100), 1000)
    ok(s.attendre(lambda: os.path.exists(s.traits(1)) and os.path.exists(s.png(1)), 5), "sauvegarde automatique")
    v = s.page(); s.trait(boucles(60, 400, 100), 1000); s.fermer(signal.SIGKILL)
    s = Session("brutal"); ok(egales(s.page(), v), "kill -9 : seul le trait des 2 dernieres secondes manque"); 
    # ecriture continue : enregistrement force toutes les 10 s environ
    t0 = time.time(); n = 0
    while time.time() - t0 < 13: s.trait(ligne(50 + n % 500, 500, 60 + n % 500, 600, 20), 200); n += 1; time.sleep(.1)
    k = len(s.lus(1)[3]); s.fermer(signal.SIGKILL)
    ok(k > 30, "ecriture sans pause : %d traits sur %d deja enregistres" % (k - 1, n))
    # temporaires laisses par un arret pendant l'ecriture
    b = open(s.traits(1), "rb").read(); png = open(s.png(1), "rb").read()
    open(s.traits(1) + ".tmp", "wb").write(b[:len(b) // 2]); open(s.png(1) + ".tmp", "wb").write(png[:50])
    s = Session("brutal"); ok("incomplete" not in s.log() and "%d traits" % k in s.log(), "temporaire partiel ignore, page intacte"); s.fermer()
    os.rename(s.traits(1), s.traits(7) + ".tmp")
    s = Session("brutal"); ok("page 7 reprise" in s.log() and "page 7 ouverte (%d traits" % k in s.log(), "temporaire complet sans page : repris"); s.fermer()
    b = open(s.traits(7), "rb").read(); open(s.traits(7), "wb").write(b[:len(b) // 2 + 3])
    s = Session("brutal"); ok("incomplete" in s.log() and "recuperes : 0" not in s.log(), "page tronquee : traits entiers recuperes")
    ok(open(s.traits(7) + ".abime", "rb").read() == b[:len(b) // 2 + 3], "original abime garde a cote")
    s.trait(ligne(100, 700, 200, 700, 20)); s.fermer(); ok(s.lus(7)[4], "page reecrite complete")
    open(s.traits(7), "wb").write(b"\xff\x00nimporte quoi" * 100)
    s = Session("brutal"); ok(s.p.poll() is None and noirs(s.page()) == 0, "fichier illisible : page vide, pas de plantage"); s.fermer()

def cas_disque_plein():
    m = os.path.join(BASE, "petit"); os.makedirs(m, exist_ok=True)
    if subprocess.call(["mount", "-t", "tmpfs", "-o", "size=1200k", "tmpfs", m]) != 0:
        ok(False, "montage tmpfs impossible (root requis)"); return
    try:
        s = Session("plein", dossier=os.path.join(m, "Notes_E60"))
        s.trait(boucles(60, 200, 100), 1000)
        ok(s.attendre(lambda: os.path.exists(s.png(1)), 5), "place suffisante : enregistre")
        b = open(s.traits(1), "rb").read(); g = os.path.join(m, "gros"); v = s.page()
        open(g, "wb").write(b"x" * 900000)
        s.trait(boucles(60, 400, 100), 1000); w = noirs(s.page())
        ok(s.attendre(lambda: "ERREUR" in s.log(), 6), "espace verifie avant d'ecrire : message a l'ecran")
        s.repos(.3); s.image().save(os.path.join(BASE, "vue_erreur.png"))
        ok(open(s.traits(1), "rb").read() == b, "ancienne version intacte")
        s.case(NOUV, .5); ok("page 2 ouverte" not in s.log(), "changement de page refuse tant que rien n'est enregistre")
        s.bouton(K_RETOUR, .5); ok(s.p.poll() is None, "quitter : question posee")
        s.repos(.3); s.image().save(os.path.join(BASE, "vue_quitter.png"))
        s.toucher(*NON, .3); os.unlink(g)
        s.case(NOUV, .8); ok("page 2 ouverte" in s.log() and len(s.lus(1)[3]) == 2, "place liberee : enregistre, aucun trait perdu")
        # disque plein pendant l'ecriture meme (l'estimation passe, l'ecriture echoue)
        s.fermer()
        subprocess.call(["mount", "-o", "remount,size=1200k,nr_inodes=8", m])
        s = Session("plein", dossier=os.path.join(m, "Notes_E60"))
        s.case(NOUV, .3)
        for i in range(8):
            try: open(os.path.join(m, "i%d" % i), "w").close()
            except OSError: break
        s.trait(boucles(60, 200, 50), 1000); r = None
        ok(s.attendre(lambda: "en echec" in s.log(), 6), "creation de fichier impossible : signale")
        s.bouton(K_RETOUR, .5); s.toucher(*OUI, .3); r = s.attente(); ok(r == 4, "Quitter quand meme : code 4 (%s)" % r)
        ok(not [f for f in os.listdir(s.notes) if f.endswith(".tmp")], "aucun temporaire laisse")
        # erreur au milieu de l'ecriture (taille de fichier limitee a 300 Ko : write echoue)
        def limite():
            import resource
            signal.signal(signal.SIGXFSZ, signal.SIG_IGN); resource.setrlimit(resource.RLIMIT_FSIZE, (300000, 300000))
        s = Session("limite", avant=limite)
        s.trait(boucles(60, 200, 100), 1000); ok(s.attendre(lambda: os.path.exists(s.png(1)), 5), "limite : premiere version ecrite")
        b = open(s.traits(1), "rb").read()
        for i in range(12): s.trait([(300 + 200 * math.sin(k / 37 + i), 420 + 250 * math.sin(k / 53 + i), 100 + (k * 7) % 900) for k in range(2000)], 0, 100)
        ok(s.attendre(lambda: "ERREUR" in s.log(), 8) and "ecriture des traits en echec" in s.log(), "echec au milieu de l'ecriture : signale")
        ok(open(s.traits(1), "rb").read() == b and os.listdir(s.notes).__len__() == 2, "version precedente intacte, temporaire supprime")
        ok(s.fermer() == 4, "SIGTERM sans pouvoir enregistrer : code 4")
    finally:
        time.sleep(.3); subprocess.call(["umount", m])

def cas_refus():
    r = subprocess.run([QEMU, BIN, "--strategie", "x"], capture_output=True); ok(r.returncode == 1, "option inconnue : code 1")
    r = subprocess.run([QEMU, BIN, "--fifo", "/nexiste/pas"], capture_output=True); ok(r.returncode == 3, "sans FIFO : code 3")
    d = os.path.join(BASE, "refus"); os.makedirs(d); f = os.path.join(d, "f"); os.mkfifo(f)
    r = subprocess.run([QEMU, BIN, "--fifo", f], capture_output=True); ok(r.returncode == 2, "sans ecran : code 2")
    m = os.path.join(d, "MainApp"); shutil.copy("/bin/sleep", m); p = subprocess.Popen([m, "20"]); time.sleep(.2)
    open(os.path.join(d, "fb"), "wb").write(b"\x5a" * 240000)
    r = subprocess.run([QEMU, BIN, "--fifo", f], capture_output=True, env=dict(os.environ, NOTES_E60_FB=os.path.join(d, "fb")))
    ok(r.returncode == 5 and open(os.path.join(d, "fb"), "rb").read() == b"\x5a" * 240000, "MainApp actif : code 5, rien de dessine")
    p.kill(); p.wait()

def cas_chaine():
    """vrai tsp2ev_notes (ARM, chemins des peripheriques remplaces par des fichiers) -> FIFO -> notes_e60"""
    s = Session("chaine"); d = s.d; src = os.path.join(DEPOT, "src", "tsp2ev_notes", "tsp2ev_notes.c")
    tty, tsp, bin_ = (os.path.join(d, n) for n in ("tty", "tsp", "tsp2ev_t"))
    for f in (tty, tsp): open(f, "wb").close()
    r = subprocess.call([os.environ.get("CC", "arm-linux-gnueabi-gcc")] + """-march=armv7-a -marm -mfloat-abi=soft -Os -ffreestanding
        -fno-builtin -fno-short-enums -fno-stack-protector -fno-pic -fno-pie -fno-asynchronous-unwind-tables -nostdlib -static -no-pie""".split()
        + ['-DDEV_TTY_PATH="%s"' % tty, '-DDEV_TSP_PATH="%s"' % tsp, '-DTOUCH_CONF_PATH="%s/absent"' % d, "-o", bin_, src])
    if not ok(r == 0, "tsp2ev_notes compile avec des chemins de test"): return
    fifo2 = os.path.join(d, "fifo2")
    t = subprocess.Popen([QEMU, bin_, "--fifo", fifo2, "--gomme", "--periode", "5"], stderr=open(os.path.join(d, "tsp.log"), "w"))
    SESSIONS.append(t)
    time.sleep(.3)                      # preconditions verifiees : le faux thread noyau peut apparaitre
    k = os.path.join(d, "ktouchparserd"); shutil.copy("/bin/sleep", k); kt = subprocess.Popen([k, "30"]); SESSIONS.append(kt)
    ok(s.attendre(lambda: "demon actif" in open(os.path.join(d, "tsp.log")).read(), 5), "tsp2ev_notes demarre")
    s.fermer(); s = Session("chaine", ["--fifo", fifo2])
    def rec(l):
        with open(tsp, "ab") as f:
            for i in range(0, len(l), 3):
                f.write(b"".join(struct.pack("<iiii", *q) for q in l[i:i + 3])); f.flush(); time.sleep(.015)
    p1 = [(100 + 2 * i, 300 + i % 5, 400 + i) for i in range(100)]
    rec([(90, 290, 0, 0)] * 3 + [q + (0,) for q in p1] + [(300, 300, 0, 0)])
    rec([(200, 280 + i, 500, 4) for i in range(40)] + [(200, 320, 0, 4)])
    rec([(100 + i, 500, 500, 0) for i in range(60)]); time.sleep(.8)          # releve perdu
    ok(noirs(s.page().crop((190, 230, 210, 260))) == 0, "gomme physique : efface a l'ecran")
    t.terminate(); ok(t.wait(5) == 0 and not os.path.exists(fifo2), "tsp2ev_notes : arret propre, FIFO supprimee")
    kt.kill(); kt.wait(); s.fermer(); l = s.lus(1)[3]
    ok([q[0] for q in l] == [0, 1, 0] and [(x, y + BARRE, p) for x, y, p, _ in l[0][2]] == p1, "plume, gomme, plume : points intacts")

def cas_volume():
    """page tres chargee : limite de points, taille des fichiers, duree"""
    s = Session("volume"); random.seed(1)
    for i in range(330):
        s.trait([(300 + 290 * math.sin(k / 37 + i), 420 + 350 * math.sin(k / 53 + i * 1.7), 100 + (k * 7) % 900) for k in range(500)], 0, 100)
    ok(s.attendre(lambda: "Page pleine" in s.log(), 60), "150000 points : message Page pleine")
    s.fermer(); l = s.lus(1)
    ok(l[4] and sum(len(t[2]) for t in l[3]) == 150000, "tout est enregistre")
    ok(egales(ouvrir_png(s.png(1)).convert("L"), traits_ecran(s)), "PNG dense valide, %d octets ; traits %d octets" % (os.path.getsize(s.png(1)), os.path.getsize(s.traits(1))))
def traits_ecran(s):
    q = Session("volume"); im = q.page(); q.fermer(); return im

def cas_apercu():
    random.seed(4)
    s = Session("apercu")
    x = ecrire(s, "Notes E60", 60, 170, 48)
    s.case(FIN); ecrire(s, "notes tests", 60, 250, 24)
    s.case(EPAIS); s.trait(boucles(60, 330, 220, 460, 20, 11), 1000)
    s.case(MOYEN)
    s.trait([(180 + 90 * math.cos(a / 30), 500 + 90 * math.sin(a / 30), 450) for a in range(192)], 1000)
    s.trait([(180 + 55 * math.cos(a / 30), 505 + 55 * math.sin(a / 30), 300 + 4 * a) for a in range(8, 87)], 1000)
    s.case(LARGE)
    for dx in (-32, 32): s.trait([(180 + dx + k % 2, 470 + k // 4, 400) for k in range(12)], 1000)
    for i, t in enumerate((FIN, MOYEN, EPAIS, LARGE)):
        s.case(t); s.trait([(320 + 230 * k / 80, 430 + 45 * i + 14 * math.sin(k / 80 * 9), int(30 + 950 * k / 80)) for k in range(81)], 1000)
    s.case(EPAIS)
    for i in range(9): s.trait(ligne(60 + 50 * i, 740, 100 + 50 * i, 650, 25, 500), 1000)
    s.case(GOMME); s.trait(ligne(50, 695, 540, 695, 60), 600); s.repos()
    s.image("panneau").save(os.path.join(BASE, "vue_page.png"))
    s.case(EFFACER, .5); s.repos(.2); s.image("panneau").save(os.path.join(BASE, "vue_effacer.png")); s.toucher(*NON, .3)
    s.fermer(); s.image("panneau").save(os.path.join(BASE, "vue_fin.png"))
    r = subprocess.run([sys.executable, os.path.join(DEPOT, "tools", "traits2png.py"), "-o", BASE, s.traits(1)], capture_output=True, text=True)
    ok(r.returncode == 0 and ouvrir_png(os.path.join(BASE, "page-0001@4x.png")).size == (2400, 2976), "rendu 4x : " + r.stdout.strip())
    hd = Image.open(os.path.join(BASE, "page-0001@4x.png")).convert("L").resize((600, 744), Image.BOX)
    diff = sum(abs(a - b) > 200 for a, b in zip(hd.tobytes(), ouvrir_png(s.png(1)).convert("L").tobytes()))
    ok(diff < 300, "rendu 4x conforme a l'ecran (%d pixels tres differents)" % diff)
    g = Image.new("L", (1230, 800), 128); g.paste(Image.open(os.path.join(BASE, "vue_page.png")), (0, 0)); g.paste(Image.open(os.path.join(BASE, "vue_effacer.png")), (630, 0))
    g.save(os.environ.get("APERCU", os.path.join(BASE, "apercu.png")))

CAS = [k[4:] for k in list(globals()) if k.startswith("cas_")]
if __name__ == "__main__":
    a = [x for x in sys.argv[1:] if x != "-k"]
    shutil.rmtree(BASE, ignore_errors=True); os.makedirs(BASE)
    bilan = []
    for c in a or CAS:
        print("== cas %s" % c); n = len(echecs); t = time.time()
        try: globals()["cas_" + c]()
        except Exception as e:
            import traceback; traceback.print_exc(file=sys.stdout); ok(False, "%s : exception %r" % (c, e))
        for p in SESSIONS:
            if p.poll() is None: p.kill(); p.wait()
        SESSIONS.clear()
        bilan.append("  %s %s (%.0f s)" % ("ok   " if len(echecs) == n else "ECHEC", c, time.time() - t))
    print("\n=== RESUME : %d verifications en echec\n%s" % (len(echecs), "\n".join(bilan)))
    if "-k" not in sys.argv: shutil.rmtree(BASE, ignore_errors=True)
    sys.exit(1 if echecs else 0)
