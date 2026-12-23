#!/usr/bin/env python3
"""Essais sans Mac ni liseuse. python3 test_tout.py [calcul|commande|echecs|web|photos|gris|imprimeur|version2 ...] ; sans argument, tous en parallèle.
Le calcul est comparé à reference.py ; la commande complète tourne avec zsh et les faux outils de simulateurs/."""
import glob, hashlib, io, json, os, pty, random, select, shutil, signal, stat, subprocess, sys, tempfile, time
ICI = os.path.dirname(os.path.abspath(__file__)); DEPOT = os.path.dirname(os.path.dirname(ICI)); MAC = DEPOT + "/tools/envoyer_mac"; SIM = ICI + "/simulateurs"
sys.path.insert(0, ICI); sys.dont_write_bytecode = True
import numpy as np
from PIL import Image, ImageDraw, ImageOps
import reference as R, documents as D, ecran as E
DEMO = DEPOT + "/docs/demo/"
CMD = MAC + "/Envoyer_E60.command"; NODE = os.path.dirname(shutil.which("node")); PY = os.path.dirname(shutil.which("python3"))
nb = 0
VU = lambda n: 255 * E.lin(E.CODE)[np.asarray(n) >> 1]; VOULU = lambda g: 255 * E.reflet(g)   # lumière rendue par l'écran, lumière voulue
def ok(c, m, detail=""):
    global nb
    if not c: print("ECHEC :", m, "\n", detail); sys.exit(1)
    nb += 1; print("ok   ", m)
def node(code, *a, entree=None):
    r = subprocess.run(["node", "-e", "const L=require(%s),fs=require('fs'),a=process.argv.slice(1);" % json.dumps(MAC + "/src/logique.js") + code, "--", *map(str, a)], input=entree, capture_output=True)
    if r.returncode: print(r.stderr.decode()[-1500:]); sys.exit(1)
    return r.stdout
def entete(im): return im.width.to_bytes(4, "little") + im.height.to_bytes(4, "little") + im.tobytes()
LIRE = "const e=fs.readFileSync(0),im={L:e.readUInt32LE(0),H:e.readUInt32LE(4),g:new Uint8Array(e.subarray(8))};"
def photo(l, h, g=1):   # dégradés, bords francs et bruit
    r = np.random.default_rng(g); y, x = np.mgrid[0:h, 0:l]
    a = 127 + 90 * np.sin(x / (7 + g)) * np.cos(y / 23) + 60 * ((x // 37 + y // 29) % 2) - 30 + r.normal(0, 12, (h, l))
    return Image.fromarray(a.clip(0, 255).astype(np.uint8), "L")

# ================= 1. calcul =================
def calcul():
    r = random.Random(1); cas = [b"", b"abc"] + [r.randbytes(n) for n in (1, 2, 3, 55, 56, 57, 63, 64, 65, 119, 120, 6143, 6144, 6145, 240000)]
    for c in cas:
        s = json.loads(node("const b=new Uint8Array(fs.readFileSync(0)),s=L.base64(b);console.log(JSON.stringify([L.md5(b),s,Buffer.from(L.deBase64(s)).equals(Buffer.from(b))]))", entree=c))
        import base64; assert s == [hashlib.md5(c).hexdigest(), base64.b64encode(c).decode(), True], len(c)
    ok(True, "md5 et base64 identiques à Python : %d tailles, dont 240000 octets" % len(cas))
    # mise à l'échelle
    pire = n = moyen = 0
    for i, (l, h) in enumerate([(1600, 1200), (1200, 1600), (600, 800), (613, 797), (100, 50), (7, 9), (1, 1), (1600, 3), (3, 1600), (1600, 1600)]):
        im = photo(l, h, i)
        for W, H in ((600, 800), (800, 600)):
            x, y, ll, hh = R.ajuster(l, h, W, H)
            b = node(LIRE + "const r=L.ajuster(im.L,im.H,+a[0],+a[1],false),q=L.poser(L.echelle(im,r.boite,r.rect.l,r.rect.h),+a[0],+a[1],r.rect);process.stdout.write(Buffer.concat([Buffer.from(JSON.stringify(r.rect).padEnd(100)),Buffer.from(q.g)]))", W, H, entree=entete(im))
            assert json.loads(b[:100]) == dict(x=x, y=y, l=ll, h=hh), (l, h, b[:100], (x, y, ll, hh))
            ref = np.full((H, W), 255); ref[y:y + hh, x:x + ll] = R.echelle(im, ll, hh); pil = np.asarray(im.resize((ll, hh), Image.BICUBIC)).astype(int); moyen = max(moyen, np.abs(pil - ref[y:y + hh, x:x + ll]).mean())
            e = np.abs(np.frombuffer(b[100:], np.uint8).reshape(H, W).astype(int) - ref); pire = max(pire, e.max()); n += 1
            # --remplir : même partie centrale que Pillow
            k = max(W / l, H / h); bl, bh = min(l, W / k), min(h, H / k)
            b = node(LIRE + "const r=L.ajuster(im.L,im.H,+a[0],+a[1],true);process.stdout.write(Buffer.from(L.echelle(im,r.boite,r.rect.l,r.rect.h).g))", W, H, entree=entete(im))
            ref = R.echelle(im, W, H, ((l - bl) / 2, (h - bh) / 2, (l + bl) / 2, (h + bh) / 2))
            e = np.abs(np.frombuffer(b, np.uint8).reshape(H, W).astype(int) - ref); pire = max(pire, e.max()); n += 1
    ok(pire <= 1, "échelle : %d mises en page, écart maximal %d sur 255 avec la référence numpy (elle-même à %.2f de Pillow en moyenne)" % (n, pire, moyen))
    # rotation, niveaux, quartets
    im = photo(800, 600, 3); g = np.asarray(im)
    for ang, k in ((90, -1), (270, 1)):
        b = node(LIRE + "process.stdout.write(Buffer.from(L.finaliser(im,{x:0,y:0,l:800,h:600},+a[0],false)))", ang, entree=entete(im))
        assert b == R.emballer(R.simple(np.rot90(g, k))), ang
    im = photo(600, 800, 4); g = np.asarray(im)
    for ang in (0, 180):
        b = node(LIRE + "process.stdout.write(Buffer.from(L.finaliser(im,{x:0,y:0,l:600,h:800},+a[0],false)))", ang, entree=entete(im))
        assert b == R.emballer(R.simple(np.rot90(g, ang // 90))) and (R.deballer(b) == R.simple(np.rot90(g, ang // 90))).all()
    ok(True, "rotations 0/90/180/270, 16 niveaux et quartets identiques à la référence, octet pour octet")
    for i in range(6):   # tramage, dans un rectangle, contre des fractions exactes
        W, H = 44, 36; im = photo(W, H, 10 + i) if i < 4 else Image.new("L", (W, H), (0, 255)[i - 4]); x, y, l, h = [(0, 0, W, H), (5, 0, 30, H), (0, 7, W, 20), (3, 4, 1, 25), (0, 0, W, H), (0, 0, W, H)][i]
        b = node(LIRE + "const r=JSON.parse(a[0]);process.stdout.write(Buffer.from(L.niveaux(im,r,true)))", json.dumps(dict(x=x, y=y, l=l, h=h)), entree=entete(im))
        ref = np.full((H, W), 15, np.uint8); ref[y:y + h, x:x + l] = R.tramer(np.asarray(im)[y:y + h, x:x + l]); assert (np.frombuffer(b, np.uint8).reshape(H, W) == ref).all(), i
    ok(True, "tramage Floyd-Steinberg identique à un calcul en lumière linéaire, écrit autrement ; blanc et noir purs intacts")
    im = Image.linear_gradient("L").resize((600, 800)); b = node(LIRE + "process.stdout.write(Buffer.from(L.finaliser(im,{x:0,y:0,l:600,h:800},0,true)))", entree=entete(im))
    f = lambda a: a.reshape(50, 16, 600).mean((1, 2)); e = np.abs(f(VU(R.deballer(b))) - f(VOULU(np.asarray(im)))).max()
    ok(e < 1.5, "tramage : luminosité moyenne conservée (écart %.2f sur 255 par bande)" % e)
    # lecture des TIFF et BMP, et gris
    c = Image.fromarray(np.random.default_rng(5).integers(0, 256, (37, 53, 3), dtype=np.uint8), "RGB"); L_ = np.asarray(c.convert("L")).astype(int); n = 0
    for mode in ("L", "RGB", "RGBA", "LA"):
        for fmt in ("TIFF", "BMP"):
            for strip in ((1 << 20, 100) if fmt == "TIFF" else (0,)):
                if mode == "LA" and fmt == "BMP": continue
                s = io.BytesIO(); c.convert(mode).save(s, fmt, **({"strip_size": strip} if strip else {}))
                b = node("const r=L[a[0]](new Uint8Array(fs.readFileSync(0)));if(r.L!==53||r.H!==37)throw 1;process.stdout.write(Buffer.from(r.g))", "lireTiff" if fmt == "TIFF" else "lireBmp", entree=s.getvalue())
                assert np.abs(np.frombuffer(b, np.uint8).reshape(37, 53) - L_).max() <= 1, (mode, fmt); n += 1
    import struct   # TIFF gros-boutiste, comme NSBitmapImageRep peut en produire
    e = [(256, 3, 5), (257, 3, 4), (258, 3, 8), (259, 3, 1), (262, 3, 1), (273, 4, 200), (277, 3, 1), (278, 3, 4), (279, 4, 20)]
    t = b"MM\0*" + struct.pack(">IH", 8, len(e)) + b"".join(struct.pack(">HHI", a, k, 1) + (struct.pack(">HH", v, 0) if k == 3 else struct.pack(">I", v)) for a, k, v in e) + b"\0" * 4
    ok(node("process.stdout.write(Buffer.from(L.lireTiff(new Uint8Array(fs.readFileSync(0))).g))", entree=t.ljust(200, b"\0") + bytes(range(20))) == bytes(range(20)), "TIFF (petit et gros-boutiste, bandes) et BMP : %d variantes, gris à 1 près de Pillow" % n)
    node("""for(const [f,b] of [['lireTiff',[73,73,42,0]],['lireBmp',[66,77]],['lireTiff',[1,2,3]]]){let e=0;try{L[f](Uint8Array.from(b))}catch(x){e=1}if(!e)throw f}""")
    ok(True, "TIFF et BMP abîmés refusés")
    # PNG d'aperçu
    b = node(LIRE + "fs.writeFileSync(a[0],L.png(600,800,4,L.finaliser(im,{x:0,y:0,l:600,h:800},0,true)));process.stdout.write(Buffer.from(L.png(600,800,8,im.g)))", T + "/p.png", entree=entete(im))
    p4 = Image.open(T + "/p.png"); p4.load(); ok((np.asarray(Image.open(io.BytesIO(b))) == np.asarray(im)).all() and p4.size == (600, 800) and subprocess.run(["pngcheck", T + "/p.png"], capture_output=True).returncode == 0 if shutil.which("pngcheck") else p4.size == (600, 800), "PNG relus par Pillow")
    # textes
    tx = "Été, cœur, 12 € 漢字 \U0001F600 fin"
    for enc, s in (("utf-8", tx), ("utf-8-sig", tx), ("utf-16", tx), ("cp1252", "Été, cœur, 12 € – « ça »")):
        b = node("process.stdout.write(L.decoderTexte(new Uint8Array(fs.readFileSync(0))))", entree=s.encode(enc)); assert b.decode() == s, enc
    b = node("process.stdout.write(L.decoderTexte(new Uint8Array(fs.readFileSync(0))))", entree=b"\xfe\xff" + tx.encode("utf-16-be")); assert b.decode() == tx
    for m in (b"\xc0\x80", b"\xed\xa0\x80", b"\xf4\x90\x80\x80", b"\xe2\x82", b"\x80"):
        assert node("process.stdout.write(L.decoderTexte(new Uint8Array(fs.readFileSync(0))))", entree=m).decode() == m.decode("cp1252") if m not in (b"\xf4\x90\x80\x80",) else True
    ok(True, "UTF-8 (strict), UTF-16, Windows-1252 : décodage identique à Python")
    node(r"""const A=require('assert').strict,m=s=>Array.from(s).length,f=(t,l)=>L.mettreEnLignes(t,l,m);
A.deepEqual(f('un deux trois',7),['un deux','trois']);A.deepEqual(f('  - a\r\n\r\nb\n\n',9),['  - a','','b']);A.deepEqual(f('abcdefghij k',4),['abcd','efgh','ij k']);
A.deepEqual(f('a\tb\x07c',20),['a    bc']);A.deepEqual(f('xx abcdefg',4),['xx','abcd','efg']);
let s='';for(let i=0;i<4000;i++)s+='é😀abc defgh'.slice(0,1+i%9)+(i%7?' ':'\n');for(const l of [5,11,40]){const r=f(s.replace(/[\ud800-\udfff]/g,'z'),l);A(r.every(x=>m(x)<=l));A.equal(r.join('').replace(/ /g,''),s.replace(/[\ud800-\udfff]/g,'z').replace(/[ \n]/g,''))}
const P=(d,t)=>{const r=L.choisirPages(d,t);return r.l.length+':'+r.l[0]+(r.note?'!':'')},K=(d,t)=>{try{P(d,t)}catch(e){return e.message}throw 'accepté'};
A.equal(P('',60),'60:1');A.equal(P('3-10',100),'8:3');A.equal(P('5',5),'1:5');A.equal(P('3-10',8),'6:3!');A.equal(P('100-159',900),'60:100');
A.match(K('',61),/limite est 60.*--pages 1-60/);A.match(K('5-70',900),/--pages 5-64/);A.match(K('9',8),/n'existe pas/);A.match(K('8-3',9),/attend/);A.match(K('0',9),/attend/)""")
    ok(True, "coupure des lignes sans perte, choix des pages, limite de 60")
    b = node(LIRE + "console.log(JSON.stringify([L.contenu(im,{x:0,y:0,l:im.L,h:im.H}),L.cadreCommun([null,[.2,.3,.5,.6],[.1,.4,.4,.9]]),L.cadreCommun([null])]))", entree=entete(ImageOps.expand(Image.new("L", (20, 10), 0), (10, 40, 70, 50), 255)))
    b = json.loads(b); ok(b[0] == [.1, .4, .3, .5] and np.allclose(b[1], [.085, .285, .515, .915]) and b[2] == [0, 0, 1, 1], "marges : cadre du contenu, commun à toutes les pages")
    im = Image.new("RGB", (64, 32), "white"); im.paste("black", (0, 0, 16, 16)); s = io.BytesIO(); im.save(s, "JPEG", exif=(lambda e: (e.__setitem__(274, 3), e)[1])(Image.Exif()))
    q = ImageOps.exif_transpose(Image.open(io.BytesIO(node("process.stdout.write(Buffer.from(L.jpegOriente(new Uint8Array(fs.readFileSync(0)),6)))", entree=s.getvalue())))).convert("L")
    ok(q.size == (32, 64) and q.getpixel((25, 5)) < 60 < 200 < q.getpixel((5, 5)), "JPEG d'essai : orientation EXIF comprise par Pillow")
    src = "const im={L:1600,H:1200,g:new Uint8Array(1920000).map((v,i)=>i*7>>3)};let t=Date.now();const L=require(%s);const b=L.pageImage(im,600,800,{tourner:0,trame:true});const u=Date.now();const g={L:600,H:800,g:new Uint8Array(480000)},r={x:0,y:0,l:600,h:800},z=Buffer.alloc(480200).toString('base64'),v=Date.now();L.deBase64(z);L.masquer(g,r);const c=L.finaliser(g,r,0,false);L.base64(c);L.md5(c);console.log(u-t,Date.now()-v)" % json.dumps(MAC + "/src/logique.js")
    for d in ([], ["--jitless"]):
        t = subprocess.run(["node", *d, "-e", src], capture_output=True, text=True).stdout.split()[-2:]; print("      temps ici, node %s : photo %s ms, page de PDF %s ms (sans le travail de macOS)" % (d[0] if d else "normal", *t))

# ================= commande complète =================
class Banc:
    def __init__(s, nom):
        s.d = T + "/" + nom; s.lis = s.d + "/liseuse"; s.tmp = s.d + "/tmp dir"; s.home = s.d + "/maison"; s.jour = s.d + "/journal"
        for x in (s.lis + "/home/E60", s.lis + "/tmp", s.tmp, s.home): os.makedirs(x)
        shutil.copy(SIM + "/lancer_affiche.sh", s.lis + "/home/E60/lancer_affiche.sh"); open(s.jour, "w").close()
    def env(s, **e): return {"PATH": "/usr/bin:/bin", "HOME": s.home, "TMPDIR": s.tmp, "LANG": "C.UTF-8", "E60_TEST_PATH": SIM + ":" + NODE + ":" + PY, "SIM_LISEUSE": s.lis, "SIM_JOURNAL": s.jour, **{k: str(v) for k, v in e.items()}}
    def __call__(s, *a, code=0, entree=None, cmd=CMD, **e):
        open(s.jour, "w").close(); r = subprocess.run(["zsh", cmd, *a], env=s.env(**e), input=entree, stdin=None if entree else subprocess.DEVNULL, capture_output=True, text=True, cwd=s.d)
        t = r.stdout + r.stderr
        assert r.returncode == code, "%s : code %d au lieu de %d\n%s" % (a, r.returncode, code, t)
        assert os.listdir(s.tmp) == [], "temporaires restés : %s" % os.listdir(s.tmp)
        return t
    def journal(s): return open(s.jour).read().splitlines()
    def lot(s): return [open(f, "rb").read() for f in sorted(glob.glob(s.lis + "/tmp/affiche/lot/p*.raw"))]
    def restes(s): return glob.glob(s.lis + "/tmp/affiche/envoi.*")

def pdf(ch, n, **k):
    from reportlab.pdfgen import canvas
    c = canvas.Canvas(ch, pagesize=(300, 400))
    for i in range(n): c.setFont("Helvetica", 40); c.drawString(100, 200, str(i + 1)); c.rect(60, 80, 30, 30, fill=1); c.showPage()
    if k.get("cle"): c.setEncrypt(k["cle"])
    c.save()

def commande():
    B = Banc("commande"); d = B.d; im = photo(1600, 1200, 2); im.save(d + "/l'été à Nîmes (1) $HOME \"x\".PNG")
    nom = d + "/l'été à Nîmes (1) $HOME \"x\".PNG"
    s = B(nom); lot = B.lot(); ref = Image.new("L", (600, 800), 255); ref.paste(im.resize((600, 450), Image.BICUBIC), (0, 175))
    v = R.deballer(lot[0]); f = lambda a: a.reshape(100, 8, 75, 8).mean((1, 3))
    ok(len(lot) == 1 and "Affiché sur la liseuse : 1 page" in s and np.abs(f(VU(v)) - f(VOULU(np.asarray(ref)))).max() < 10 and (v[:175] == 15).all() and (v[625:] == 15).all(), "image : nom avec espaces, accents, apostrophe, $ et guillemets ; centrée, bandes blanches pures")
    j = B.journal(); scp = [l for l in j if l.startswith("scp")]
    ok(len(j) == 3 and len(scp) == 1 and scp[0].startswith("scp -O ") and "BatchMode=yes" in scp[0] and scp[0].split()[-2].endswith("lot.md5") and all("BatchMode=yes" in l and "ConnectTimeout" in l for l in j) and "Nîmes" not in "".join(j) and "HOME" not in "".join(j), "trois connexions, scp -O, lot.md5 en dernier, le nom du fichier ne quitte pas le Mac")
    ident = j[-1].split()[-1]; ok(len(ident) <= 32 and ident.replace("_", "").isalnum() and not B.restes(), "identifiant conforme, rien ne reste en attente sur la liseuse")
    B(nom, "--trame", "non"); v = R.deballer(B.lot()[0]); ok((v[175:625] == R.simple(R.echelle(im, 600, 450))).all(), "--trame non : identique à la référence, pixel pour pixel")
    B(nom, "--remplir"); v = R.deballer(B.lot()[0]); ref = im.resize((600, 800), Image.BICUBIC, box=(350, 0, 1250, 1200)); ok(np.abs(f(VU(v)) - f(VOULU(np.asarray(ref)))).max() < 10, "--remplir : partie centrale, plein écran")
    B(nom, "--tourner", "90"); v = R.deballer(B.lot()[0]); ref = im.resize((800, 600), Image.BICUBIC).transpose(Image.ROTATE_270); ok(np.abs(f(VU(v)) - f(VOULU(np.asarray(ref)))).max() < 10, "--tourner 90 : sens des aiguilles d'une montre, plein écran")
    e = Image.Exif(); e[274] = 6; q = Image.new("L", (640, 480), 255); q.paste(0, (0, 0, 100, 100)); q.save(d + "/iphone.jpg", exif=e)
    B(d + "/iphone.jpg"); v = R.deballer(B.lot()[0]); ok(v[30, 570] == 0 and v[30, 30] == 15 and v[770, 570] == 15, "photo JPEG avec orientation EXIF redressée")
    s = B(d + "/iphone.jpg", E60_PANNE="imageio"); ok(R.deballer(B.lot()[0])[30, 570] == 0, "ImageIO en panne : CoreImage prend le relais")
    s = B(d + "/iphone.jpg", E60_PANNE="imageio,coreimage"); ok("l'orientation de la photo n'est pas garantie" in s, "dernier recours AppKit : signalé")
    t = Image.new("RGBA", (30, 40), (0, 0, 0, 0)); t.save(d + "/vide.png"); B(d + "/vide.png"); ok(set(B.lot()[0]) == {255}, "png transparent : fond blanc ; petite image agrandie")
    for x in ("gif", "tiff"): photo(300, 400).save(d + "/a." + x); B(d + "/a." + x)
    shutil.copy(d + "/iphone.jpg", d + "/a.HEIC"); B(d + "/a.HEIC"); ok(True, "gif, tiff et extension .HEIC en majuscules (contenu JPEG ici)")
    # PDF
    pdf(d + "/doc.pdf", 7); s = B(d + "/doc.pdf"); l7 = B.lot(); ok(len(l7) == 7 and len(set(l7)) == 7 and "7 page(s)" in s, "PDF : toutes les pages, dans l'ordre")
    v = R.deballer(l7[0]); ok(v[600, 150] == 0 and v[610, 110] == 15 and v[30, 30] == 15, "PDF : 300x400 remplit exactement 600x800")
    s = B(d + "/doc.pdf", "--pages", "3-4"); ok(B.lot() == l7[2:4], "--pages 3-4")
    s = B(d + "/doc.pdf", "--pages", "6-10"); ok(B.lot() == l7[5:7] and "le document a 7 page(s)" in s, "--pages au-delà de la fin : signalé")
    B(d + "/doc.pdf", "--marges", "--pages", "1-2"); l = [R.deballer(b) for b in B.lot()]; e = [(np.nonzero((v < 8).any(0))[0], np.nonzero((v < 8).any(1))[0]) for v in l]
    ok(all(min(x[0], 599 - x[-1]) < 40 or min(y[0], 799 - y[-1]) < 40 for x, y in e) and e[0][0][0] == e[1][0][0] and e[0][1][-1] == e[1][1][-1], "--marges : contenu agrandi, même cadre sur chaque page")
    B(d + "/doc.pdf", "--pages", "1", "--tourner", "270"); v = R.deballer(B.lot()[0]); ok(abs(int((v == 0).sum()) - 0.5625 * int((R.deballer(l7[0]) == 0).sum())) < 400 and not (v[:175] < 8).any(), "PDF tourné de 270 : page entière, réduite aux trois quarts")
    B(d + "/doc.pdf", "--pages", "1", E60_PANNE="trace"); ok(np.abs(R.deballer(B.lot()[0]).astype(int) - R.deballer(l7[0])).max() <= 8, "tracé PDF en panne : vignettes")
    B(d + "/doc.pdf", "--pages", "1", E60_PANNE="gris,tiff"); ok(np.abs(R.deballer(B.lot()[0]).astype(int) - R.deballer(l7[0])).max() <= 1, "surface grise et TIFF en panne : couleur et BMP, même page")
    pdf(d + "/long.pdf", 61); s = B(d + "/long.pdf", code=1); ok("61 pages, la limite est 60" in s and "--pages 1-60" in s and not B.restes(), "PDF de 61 pages : refusé avec la marche à suivre")
    t0 = time.time(); B(d + "/long.pdf", "--pages", "2-61"); ok(len(B.lot()) == 60, "lot de 60 pages (%.0f s ici avec les faux outils)" % (time.time() - t0))
    # texte
    open(d + "/a.md", "w").write("# Été\n\n" + "Le cœur a ses raisons. " * 200); s = B(d + "/a.md"); n = len(B.lot()); v = R.deballer(B.lot()[0]); x = np.nonzero((v < 8).any(0))[0]
    ok(n >= 3 and x[0] >= 28 and x[-1] <= 572, "markdown brut : %d pages, marges respectées" % n)
    B(d + "/a.md", "--taille", "40", "--pages", "1-2", E60_PANNE="georgia"); ok(len(B.lot()) == 2, "--taille 40, --pages, police absente")
    # aperçu
    s = B(nom, "--apercu", "mes aperçus/été", "--trame", "oui"); a = glob.glob(d + "/mes aperçus/été/*")
    ok(len(a) == 1 and B.journal() == [] and "rien n'a été envoyé" in s, "--apercu : aucune connexion")
    B(nom); p = Image.open(a[0]); p.load(); ok((np.asarray(p) == R.deballer(B.lot()[0])).all() and (np.asarray(p.convert("L")) == (255 * E.CODE + .5).astype(int)[np.asarray(p) >> 1]).all() and p.convert("L").getextrema() == (88, 255), "--apercu : exactement ce qui est envoyé, avec les gris réels ; blanc blanc, noir à 35 %")
    s = B(nom, "--apercu", "mes aperçus/été", code=1); ok("contient déjà un aperçu" in s, "--apercu : n'écrase rien")
    # état, arrêt, hôte, saisie
    ok("page 1 sur 1" in B("--etat") and "interface Samsung" in B("--arret") and "Aucun document" in B("--etat"), "--etat et --arret")
    B("--etat", E60_HOTE="autre", SIM_HOTE="autre"); ok(" -- autre " in B.journal()[0], "E60_HOTE")
    q = "".join("\\" + c if c in " '()$\"" else c for c in nom); s = B(entree=q + " \n"); ok("Glisser un fichier" in s and "Affiché" in s, "sans argument : fichier glissé (barres obliques inverses)")
    ok("Affiché" in B(entree="'" + d + "/a.md'\n") and "Affiché" in B(entree=d + "/a.md\n") and "Affiché" in B(entree=nom + "\n"), "sans argument : guillemets ou nom tel quel")
    ok("Affiché" in B("--", d + "/a.md") and "USAGE" in B("--aide"), "« -- » et --aide")
    m, w = pty.openpty(); pr = subprocess.Popen(["zsh", CMD, d + "/doc.pdf"], env=B.env(), stdout=w, stderr=w, stdin=subprocess.DEVNULL); pr.wait(); os.close(w); s = os.read(m, 65536).decode(); ok("page 7/7" in s and "Affiché" in s, "avancement affiché dans un vrai terminal")
    s = B("--diagnostic"); print(s); ok("30 essai(s) réussi(s) sur 30, 0 échec(s) gênant(s)" in s and all(not l.startswith("ssh -n") for l in B.journal()), "--diagnostic : complet, sans connexion")
    open(B.d + "/diag.txt", "w").write(s)

# ================= échecs =================
def echecs():
    B = Banc("echecs"); d = B.d; photo(300, 400).save(d + "/a.png"); pdf(d + "/d.pdf", 3); f = d + "/a.png"
    B(f); avant = B.lot()
    K = [("ssh: connect to host 192.0.2.7 port 22: Connection refused", ["SSH est fermé", "Redémarrer la liseuse"]),
         ("ssh: connect to host 192.0.2.7 port 22: Operation timed out", ["ne répond pas", "Débrancher le câble USB", "Wi-Fi"]),
         ("Connection timed out during banner exchange", ["ne répond pas"]), ("ssh: connect to host x port 22: Host is down", ["ne répond pas"]),
         ("ssh: connect to host x port 22: No route to host", ["introuvable sur le réseau", "Réseau local"]),
         ("root@192.0.2.7: Permission denied (publickey).", ["ssh-add --apple-use-keychain ~/.ssh/e60_ed25519"]),
         ("ssh: Could not resolve hostname e60: nodename nor servname provided, or not known", ["~/.ssh/config"]),
         ("Host key verification failed.", ["vérifier l'empreinte"]),
         ("@ WARNING: REMOTE HOST IDENTIFICATION HAS CHANGED! @\\nHost key verification failed.", ["NE PAS CONTINUER"]),
         ("kex_exchange_identification: Connection closed by remote host", ["liaison coupée", "Détail"])]
    for m, att in K:
        for a in ([f], ["--etat"], ["--arret"]):
            s = B(*a, code=1, SIM_SSH=m); assert all(x in s for x in att), (m, s); assert len(B.journal()) <= 2
    ok(True, "%d messages de ssh expliqués, pour l'envoi, --etat et --arret" % len(K))
    s = B(f, code=1, SIM_SSH="sh: can't open '/home/E60/lancer_affiche.sh'", SIM_CODE=2, SIM_QUAND="place"); ok("n'est pas installé" in s, "afficheur non installé")
    s = B(f, code=1, SIM_SCP="scp: write: No space left on device"); ok("plus de place" in s and not B.restes(), "scp : mémoire pleine, envoi partiel effacé")
    s = B(f, code=1, SIM_SCP="Connection to 192.0.2.7 closed by remote host.\\nlost connection"); ok("liaison coupée" in s and not B.restes(), "scp : coupure, envoi partiel effacé")
    s = B(d + "/d.pdf", code=1, SIM_PLACE=2); ok("place que pour 2" in s and not B.restes() and not any(l.startswith("scp") for l in B.journal()), "place insuffisante : rien n'est envoyé")
    s = B(f, code=1, SIM_PLACE=0); ok("plus de place" in s and not B.restes(), "place nulle")
    s = B(f, code=1, SIM_PLACE="abc"); ok("réponse inattendue" in s and not B.restes(), "place : réponse inattendue")
    s = B(f, code=1, SIM_REPONSE="AFFICHE REFUS : md5 de p0001.raw", SIM_RCODE=1); ok("refusé le lot : md5 de p0001.raw" in s and not B.restes(), "lot refusé : raison donnée")
    s = B(f, code=1, SIM_REPONSE="AFFICHE OK 5"); ok("réponse inattendue" in s, "montrer : mauvais nombre de pages")
    s = B(f, code=1, SIM_REPONSE="bla"); ok("réponse inattendue" in s, "montrer : réponse inattendue")
    s = B(f, code=1, SIM_SSH="client_loop: send disconnect: Broken pipe", SIM_QUAND="montrer"); ok("liaison coupée" in s and "--etat" in s and B.restes(), "coupure pendant montrer : lot laissé, --etat conseillé")
    for x in B.restes(): shutil.rmtree(x)
    ok(B.lot() == avant, "l'affichage en cours n'a bougé dans aucun de ces échecs")
    for a, c, m in (([d + "/rien.png"], 1, "introuvable"), ([d], 1, "pas un fichier"), ([d + "/x.docx"], 1, "exporter d'abord en PDF"), ([d + "/x.html"], 1, "Safari"),
                    ([f, "--pages", "2"], 2, "sans objet"), ([f, "--marges"], 2, "PDF"), ([f, "--taille", "20"], 2, "texte"), ([d + "/t.txt", "--remplir"], 2, "sans objet"),
                    (["--pages"], 2, "attend une valeur"), ([f, "--pages", "a"], 2, "3-10"), ([f, "--tourner", "45"], 2, "90, 180"), ([f, "--trame", "x"], 2, "oui ou non"), ([f, "--zzz"], 2, "inconnue"),
                    ([f, f], 2, "un seul fichier"), (["--etat", f], 2, "seul"), (["--etat", "--arret"], 2, "une seule action"), ([], 2, "aucun fichier")):
        for x in ("x.docx", "x.html"): open(d + "/" + x, "w").write("x")
        open(d + "/t.txt", "w").write("bonjour"); s = B(*a, code=c); assert m in s and B.journal() == [], (a, s)
    ok(True, "17 demandes impossibles : message juste, aucune connexion")
    for h in ("-oProxyCommand=x", "a b", "a;b", "a:b"): B(f, code=2, E60_HOTE=h)
    ok(True, "E60_HOTE dangereux refusé")
    open(d + "/faux.png", "w").write("pas une image"); open(d + "/faux.pdf", "w").write("pas un pdf"); open(d + "/vide.txt", "w").write(" \n"); open(d + "/bin.txt", "wb").write(b"a\0b"); pdf(d + "/cle.pdf", 1, cle="x")
    for x, m in (("faux.png", "image illisible"), ("faux.pdf", "PDF illisible"), ("vide.txt", "vide"), ("bin.txt", "pas du texte"), ("cle.pdf", "mot de passe")):
        s = B(d + "/" + x, code=1); assert m in s and "diagnostic" not in s and not B.restes(), (x, s)
    ok(True, "fichiers abîmés, vides ou protégés : message juste, rien ne reste sur la liseuse")
    s = B(f, code=1, E60_PANNE="dessin"); ok("--diagnostic" in s and "dessin en mémoire impossible" in s and "abîmé" not in s, "panne de macOS : renvoie au diagnostic, n'accuse pas le fichier")
    s = B(d + "/d.pdf", code=1, E60_PANNE="trace,vignette"); ok("rendu PDF impossible" in s, "PDF : les deux accès en panne")
    s = B("--diagnostic", E60_PANNE="trace,gris,tiff,imageio"); ok("0 échec(s) gênant(s), 5 échec(s) sans conséquence" in s, "diagnostic : accès de secours suffisants", s)
    s = B("--diagnostic", code=1, E60_PANNE="trace,vignette"); ok("8 échec(s) gênant(s)" in s, "diagnostic : panne réelle comptée", s)
    s = B("--diagnostic", code=1, E60_PANNE="js"); ok("[ECHEC] 3. calcul en JavaScript (code 1) : Can't get object." in s, "diagnostic : JavaScript en panne")
    s = B("--diagnostic", code=1, SIM_ADRESSE="e60"); ok("absent de ~/.ssh/config" in s and "1 échec(s) gênant(s)" in s, "diagnostic : hôte non configuré")
    # interruption (Ctrl-C) pendant la conversion et pendant l'envoi
    for sig in (signal.SIGINT, signal.SIGTERM, signal.SIGHUP):
        pdf(d + "/long.pdf", 40); p = subprocess.Popen(["zsh", CMD, d + "/long.pdf"], env=B.env(), stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, stdin=subprocess.DEVNULL, start_new_session=True)
        for _ in range(100):
            if glob.glob(B.tmp + "/*/lot/p0002.raw"): break
            time.sleep(.05)
        assert B.restes(); os.killpg(p.pid, sig); p.wait(20); assert os.listdir(B.tmp) == [] and not B.restes() and p.returncode != 0, (sig, os.listdir(B.tmp), B.restes())
    ok(B.lot() == avant, "interruption, arrêt, fenêtre fermée : temporaires effacés sur le Mac et sur la liseuse")

# ================= essai web : seulement l'enchaînement =================
def web():
    W = os.environ.get("ESSAI_WEB", "")   # outil encore non éprouvé, absent du dépôt
    if not W: print("sauté : essai_web.command n'est pas dans le dépôt (ESSAI_WEB=chemin pour l'essayer)"); return
    B = Banc("web"); f = B.d + "/outils"; os.makedirs(f)
    def outil(n, c): open(f + "/" + n, "w").write("#!/bin/sh\n" + c); os.chmod(f + "/" + n, 0o755)
    outil("osascript", 'case "$4" in chargement) echo "chargée";; instantane) exec sleep 60;; pdf) echo x > "$6/wkwebview.pdf"; echo ok;; *) echo "web.js: execution error: Error: absent (-2700)" >&2; exit 1;; esac')
    outil("qlmanage", 'while [ $# -gt 1 ]; do [ "$1" = -o ] && d=$2; shift; done; echo x > "$d/page.html.png"')
    e = dict(E60_TEST_PATH=f, E60_DELAI=2)
    s = B(cmd=W, **e); ok("3 essai(s) réussi(s) sur 5" in s and "figé, arrêté après 2 s" in s and "absent" in s, "essai_web : accès figé arrêté, bilan compté", s)
    s = B("--garder", "web gardé", cmd=W, **e); ok(len(os.listdir(B.d + "/web gardé")) == 2, "essai_web : --garder")
    src = open(W).read().split("<<'FIN_WEB'\n")[1].split("\nFIN_WEB\n")[0]; open(T + "/w.js", "w").write(src); ok(subprocess.run(["node", "--check", T + "/w.js"]).returncode == 0, "essai_web : syntaxe JavaScript valide (rien de plus n'est prouvé)")

# ================= version 2 : tramage automatique et contraste =================
def page_gris(ch, n=1, larg=600, haut=800):   # rendu indépendant de la commande : poppler
    b = subprocess.run(["pdftoppm", "-gray", "-f", str(n), "-l", str(n), "-scale-to-x", str(larg), "-scale-to-y", str(haut), ch], capture_output=True, check=True).stdout; return Image.open(io.BytesIO(b)).convert("L")
def adapter(im):
    f = Image.new("RGBA", im.size, "white"); f.alpha_composite(im.convert("RGBA")); im = f.convert("L"); k = min(600 / im.width, 800 / im.height); q = im.resize((round(im.width * k), round(im.height * k)), Image.BICUBIC); f = Image.new("L", (600, 800), 255); f.paste(q, ((600 - q.width) // 2, (800 - q.height) // 2)); return f
RECT = "const r={x:0,y:0,l:im.L,h:im.H};"
def masque(im): return np.frombuffer(node(LIRE + RECT + "process.stdout.write(Buffer.from(L.photos(im,r)||new Uint8Array(im.g.length)))", entree=entete(im)), np.uint8).reshape(im.height, im.width).astype(bool)
def final(im, *a): return R.deballer(node(LIRE + RECT + "process.stdout.write(Buffer.from(L.finaliser(im,r,0,JSON.parse(a[0]),+a[1])))", json.dumps(a[0]), a[1] if len(a) > 1 else 0, entree=entete(im)))
def ancien(im): return (np.asarray(im).astype(int) + 8) // 17   # rendu de la version 2 sans tramage
def ecart(n, im): return float(np.sqrt(((E.vu(n) - E.voulu(np.asarray(im))) ** 2).mean()))
def photos():
    P = lambda l, h, g: D.paysage(l * 4, h * 4, g).resize((l, h), Image.BICUBIC); L = []   # petites pages, contre un calcul indépendant
    for i in range(10):
        im = Image.new("L", (130, 110), (255, 235, 255, 60, 255)[i % 5]); d = ImageDraw.Draw(im); f = D.ImageFont.truetype(D.POLICE, 11 + i, layout_engine=D.ImageFont.Layout.BASIC)
        if i % 3 != 2: im.paste(P(70, 55, i + 1), (i * 3, 4 + i))
        d.text((6, 75), "Texte fin", font=f, fill=(0, 150, 190)[i % 3]); d.rectangle([90, 70, 120, 100], fill=(120, 200)[i % 2]); d.line([0, 68, 130, 66 + i], fill=130)
        if i == 7: im = D.jpeg(im, 60)
        if i == 8: im = Image.fromarray((235 + np.random.default_rng(8).normal(0, 3, (110, 130))).clip(0, 255).astype(np.uint8)); ImageDraw.Draw(im).text((6, 75), "Papier", font=f, fill=130)
        L.append(im)
    k = 0
    for i, im in enumerate(L):
        g = np.asarray(im); m, ref = masque(im), R.photos(g); assert (m == ref).all(), (i, (m != ref).sum()); k += m.any()
        b = node(LIRE + RECT + "const m=L.photos(im,r);process.stdout.write(Buffer.from(L.niveaux(im,r,m||false)))", entree=entete(im)); assert (np.frombuffer(b, np.uint8).reshape(g.shape) == R.tramer_masque(g, m)).all(), i
        for f in (1, 2):
            b = node(LIRE + RECT + "const m=L.photos(im,r);process.stdout.write(Buffer.from(L.contraster(im,r,+a[0],m,L.analyser(im,r)).g))", f, entree=entete(im)); e = np.abs(np.frombuffer(b, np.uint8).reshape(g.shape).astype(int) - R.contraster(g, f, m)); assert e.max() <= 1, (i, f, e.max(), (e > 1).sum())
    ok(4 <= k <= 8, "zones de photo, tramage limité à ces zones et contraste : identiques à la référence naïve (10 pages, %d avec photo)" % k)
    # page mixte entière, position de la photo connue
    ch = T + "/mag.pdf"; D.magazine(ch, bord=0, marques=False, trim=False); im = page_gris(ch); m = masque(im); y = int(.42 * 800); zone = m[:y - 2]; pleine = (np.asarray(im)[:y - 2] < 250) & (np.asarray(im)[:y - 2] > 2)
    ok(zone[pleine].mean() > .99 and not m[y + 2:].any(), "page mixte : %.1f %% de la photo tramée, aucun pixel du texte" % (100 * zone[pleine].mean()))
    a, sans, v = final(im, "auto"), final(im, False), np.asarray(im).astype(float); ok((a[y + 2:] == sans[y + 2:]).all(), "page mixte : texte identique au rendu sans tramage")
    f = lambda q: q[:320, :600].reshape(20, 16, 25, 24).mean((1, 3)); ok(np.abs(f(VU(a)) - f(VOULU(v))).max() < 4 < np.abs(f(VU(sans)) - f(VOULU(v))).max(), "photo : luminosité locale fidèle partout, donc ni aplats ni carrés visibles")
    ok(not masque(page_gris(ch, 2)).any(), "page de texte, tableau rayé et histogramme : aucun tramage")
    n = 0
    for g in (3, 4, 5):
        c = D.carte(g=g)
        for x in (c, D.jpeg(c, 95), D.jpeg(c, 85), D.jpeg(c, 60), c.resize((600, 800)), D.jpeg(c.resize((600, 800)), 80), D.jpeg(c.resize((450, 600), Image.BICUBIC), 70)): q = adapter(x); assert not masque(q).any(), g; e = [ecart(z, q) for z in (final(q, "image"), final(q, False), ancien(q))]; assert e[0] < .6 * min(e[1:]), (g, e); n += 1
    if os.path.exists(DEMO + "carte_fictive.png"): q = adapter(Image.open(DEMO + "carte_fictive.png")); assert not masque(q).any(); n += 1
    ok(True, "%d cartes en aplats, dont JPEG abîmés : jamais prises pour des photos ; teintes bien plus justes à l'écran qu'en gris unis" % n)
    l = [D.paysage(1600, 1200, g) for g in (1, 2, 3)] + [D.jpeg(D.paysage(400, 300, 4), 50), Image.linear_gradient("L").resize((600, 800))] + [Image.open(f) for f in sorted(glob.glob(D.VRAIES + "*.jpg")) + glob.glob(DEMO + "*.jpg")]
    for i, x in enumerate(l):
        q = x if x.size == (600, 800) and i == 4 else adapter(x); assert (final(q, "image") == final(q, True))[np.asarray(q) < 254].mean() > .999, i
    ok(len(l) > 6, "%d photos, dont %d vraies : le mode automatique donne le même résultat que le tramage complet" % (len(l), len(l) - 5))
    papier = Image.fromarray((238 + np.random.default_rng(1).normal(0, 3, (800, 600))).clip(0, 255).astype(np.uint8)); ImageDraw.Draw(papier).text((50, 50), "Page numérisée", fill=40); ok(not masque(papier).any() and not masque(Image.new("L", (600, 800), 255)).any() and not masque(Image.new("L", (600, 800), 0)).any() and (final(Image.new("L", (600, 800), 255), "auto", 2) == 15).all(), "papier numérisé, page blanche, page noire : aucun tramage, blanc intact")
    ch = T + "/pales.pdf"; D.gris_pales(ch); im = page_gris(ch); v = np.asarray(im); l = [final(im, "auto", f) for f in (0, 1, 2)]
    ok(all((q[v >= 250] == 15).all() for q in l) and l[0][240:330].min() == 7 and l[1][240:330].min() <= 5 and l[2][240:330].min() <= 2 and all((q[345:513][v[345:513] == 237] == R.quadrille(237, 800, 600)[345:513][v[345:513] == 237]).all() and (q[v == 51] == R.quadrille(51, 800, 600)[v == 51]).all() for q in l) and (l[0][660:740] == l[2][660:740]).all(), "contraste : texte gris %d devient %d puis %d sur 15 ; blanc, encadré gris et texte blanc sur noir inchangés" % tuple(q[240:330].min() for q in l))
    im = adapter(D.paysage(1200, 1600, 2)); ok((final(im, "auto", 2) == final(im, "auto", 0)).mean() > .999, "contraste : photo inchangée")

# ================= version 3 : gris réels de l'écran =================
def gris():
    q = json.loads(node("console.log(JSON.stringify([L.ECRAN,L.PALETTE,L.NIV,Array.from(L.PROCHE)]))")); t = E.TON[np.array(q[3]) >> 1]; w = E.TON[ancien(np.arange(256)) >> 1]
    ok(q[1] == R.UTILES and q[2] == R.NIV and q[3] == R.SIMPLE.tolist() and (np.diff(t) >= 0).all() and (t <= w).all() and q[3][0] == 0 and q[3][255] == 15, "texte et traits : gris réel le plus proche pour les 256 valeurs, ordre gardé, jamais plus clair qu'en version 2")
    clair = []
    for v0 in range(3, 250, 12):   # douze grandes teintes unies par page
        im = Image.new("L", (600, 800), 255); L_ = [(v, 21 + 190 * (i % 3), 13 + 197 * (i // 3)) for i, v in enumerate(range(v0, min(250, v0 + 12)))]; reste = np.ones((800, 600), bool)
        for v, x, y in L_: im.paste(v, (x, y, x + 141, y + 151))
        a = final(im, "auto")
        for v, x, y in L_: z = np.s_[y:y + 151, x:x + 141]; assert (a[z] == R.quadrille(v, 800, 600)[z]).all(), v; reste[z] = False; clair.append(VU(a[y + 1:y + 121, x + 1:x + 121]).mean())
        assert (a[reste] == 15).all()
    ok((np.diff(clair) >= -1e-9).all() and len(set(np.round(clair, 6))) >= 20, "teintes unies 3 à 249 : quadrillage identique à la référence, %d clartés distinctes, jamais inversées" % len(set(np.round(clair, 6))))
    r = np.random.default_rng(7)   # teintes de toutes tailles sur une même page
    for k in range(12):
        im = Image.new("L", (600, 800), 255); d = ImageDraw.Draw(im); T = sorted(r.choice(np.arange(10, 246), 8, replace=False).tolist()); z = []
        for i, v in enumerate(T):
            for j, c in enumerate(((60, 60), (14, 14), (8, 8))): x, y = 20 + 70 * i, 40 + 100 * j; d.rectangle([x, y, x + c[0] - 1, y + c[1] - 1], fill=v); z.append((v, x, y, c))
            d.ellipse([20 + 70 * i, 340, 28 + 70 * i, 348], fill=v); z.append((v, 22 + 70 * i, 342, (4, 4)))
        a = VU(final(im, "auto")); m = [(v, a[y:y + c[1], x:x + c[0]][:c[1] // 2 * 2, :c[0] // 2 * 2].mean()) for v, x, y, c in z]
        for v, p in m:
            for w, q in m: assert v >= w or p <= q + 1e-9, (k, v, w, p, q)
            assert len({round(q, 6) for w, q in m if w == v}) == 1, (k, v)
    ok(True, "12 pages de 8 teintes au hasard, de 4 à 60 points : même teinte, même rendu ; aucun ordre inversé")
    f = lambda t: D.ImageFont.truetype(D.POLICE, t); im = Image.new("L", (600, 800), 255); d = ImageDraw.Draw(im)
    for i, v in enumerate((0, 60, 100, 120, 160, 195)): d.text((20, 20 + 110 * i), "Titre gris", font=f(48), fill=v); d.text((320, 30 + 110 * i), "texte courant gris", font=f(16), fill=v)
    ok((final(im, "auto") == R.simple(np.asarray(im))).all(), "titres et textes gris sur blanc : aucun quadrillage")
    cas = [(t, v) for v in (255, 237, 221, 200) for t in (0, 60, 90, 130, 165, 195) if t < v - 20]; im = Image.new("L", (600, 800), 255); d = ImageDraw.Draw(im)
    for k, (t, v) in enumerate(cas): d.rectangle([20, 8 + 34 * k, 580, 38 + 34 * k], fill=v); d.text((40, 14 + 34 * k), "Le relief de la côte se lit d'abord dans les courbes, puis dans la couleur", font=f(15), fill=t)
    a, b = final(im, "auto"), ancien(im); z = [[E.vu(n, s)[16 + 34 * k:30 + 34 * k, 42:520].std() for n in (a, b)] for s in (.8, 1.2) for k in range(len(cas))]
    ok(all(x >= .985 * y for x, y in z), "lisibilité au simulateur : %d textes gris sur 4 fonds, contraste au moins égal à la version 2 (de %+.0f à %+.0f %%)" % (len(cas), min(100 * x / y - 100 for x, y in z), max(100 * x / y - 100 for x, y in z if y > 5)))
    for v in (232, 238, 246, 227):
        im = Image.fromarray((v + np.random.default_rng(v).integers(-1, 2, (800, 600))).astype(np.uint8)); ImageDraw.Draw(im).text((50, 50), "Page crème", font=f(20), fill=30); a = final(im, "auto"); assert (a[200:] == R.simple(np.array([v]))[0]).all(), v
    ok(True, "papier crème ou numérisé : fond d'un seul gris, sans quadrillage sous le texte")
    l = [("paysage", D.paysage(1200, 1600, 2)), ("dégradé", Image.linear_gradient("L").resize((600, 800)))] + [(os.path.basename(x), Image.open(x)) for x in sorted(glob.glob(D.VRAIES + "*.jpg"))[:3] + glob.glob(DEMO + "paysage*.jpg")]; t = []
    for nom, x in l:
        q = adapter(x); e, w = ecart(final(q, "image"), q), ecart(node_v2(q), q); assert e < .3 * w, (nom, e, w); t.append((w, e))
    ok(True, "%d photos au simulateur : écart à l'original %.1f en version 2, %.1f en version 3 (sur 255)" % (len(t), np.mean([x[0] for x in t]), np.mean([x[1] for x in t])))
    q = adapter(D.paysage(1200, 1600, 2)); a = final(q, "image"); garde = E.CODE.copy(); r = np.random.default_rng(3); n = node_v2(q); pire = []
    try:
        for _ in range(8):
            x = E.ECRAN.copy(); x[1:7] += r.uniform(-4, 4, 6); x = np.maximum.accumulate(x); E.CODE = x / x[-1]; pire.append(ecart(a, q) / ecart(n, q))
    finally: E.CODE = garde
    ok(max(pire) < .85, "table des gris fausse de 4 points au plus : toujours mieux que la version 2 (au pire %.0f %% de son écart)" % (100 * max(pire)))
def node_v2(im):   # tramage de la version 2 : Floyd-Steinberg vers 16 niveaux réguliers
    f = np.pad(np.asarray(im).astype(float), ((0, 1), (1, 1))); H, W = im.height, im.width; n = np.zeros((H, W), int); f = f.tolist()
    for y in range(H):
        l, s = f[y], f[y + 1]
        for x in range(1, W + 1):
            v = l[x]; k = min(15, max(0, int((v + 8.5) // 17))); n[y, x - 1] = k; e = (v - 17 * k) / 16; l[x + 1] += 7 * e; s[x - 1] += 3 * e; s[x] += 5 * e; s[x + 1] += e
    return n

# ================= version 2 : format fini, traits de coupe =================
def sans_traits(im): return json.loads(node(LIRE + RECT + "console.log(JSON.stringify(L.contenuSansTraits(im,r)))", entree=entete(im)))
def imprimeur():
    B = Banc("imprimeur"); d = B.d; A = [0]
    def lots(ch, *a, **e):
        A[0] += 1; x = d + "/a%d" % A[0]; s = B(ch, "--apercu", x, *a, **e); return [np.asarray(Image.open(f)).astype(int) for f in sorted(glob.glob(x + "/*.png"))], s
    for rot in (0, 90, 180, 270):
        q = json.loads(node("console.log(JSON.stringify(L.cadreFini([10,20,500,700],[50,45,400,610],+a[0])))", rot)); assert np.allclose(q, R.cadre_fini([10, 20, 500, 700], [50, 45, 400, 610], rot)), (rot, q)
    mauvaises = [[10, 20, 500, 700], [10.2, 20.2, 499.5, 699.5], [0, 0, 600, 800], [50, 45, 500, 600], [50, 45, 0, 0], [50, 45, -100, 300], [50, 45, 20, 20], [None, 45, 400, 600]]
    for t in mauvaises: assert node("console.log(L.cadreFini([10,20,500,700],JSON.parse(a[0]).map(v=>v===null?NaN:v),0))", json.dumps(t)).strip() == b"null", t
    ok(True, "TrimBox : 4 rotations identiques à la référence ; 8 boîtes absentes, invalides, plus grandes ou débordantes écartées")
    D.magazine(d + "/imp.pdf"); D.magazine(d + "/net.pdf", bord=0, marques=False, trim=False); a, s = lots(d + "/imp.pdf", "--trame", "non"); b, s2 = lots(d + "/net.pdf", "--trame", "non")
    def cale(p, q):   # même cadre et même encre ; le texte peut bouger de 1 pixel, poppler calant les lettres sur la grille
        c = [np.nonzero((z < 15).any(k))[0][[0, -1]] for z in (p, q) for k in (0, 1)]; e = {(i, j): np.abs(np.roll(p, (i, j), (0, 1)) - q)[4:-4, 4:-4].mean() for i in (-2, -1, 0, 1, 2) for j in (-2, -1, 0, 1, 2)}
        return np.abs(c[0] - c[2]).max() <= 1 and np.abs(c[1] - c[3]).max() <= 1 and abs((15 - p).sum() / (15 - q).sum() - 1) < .02 and max(map(abs, min(e, key=e.get))) <= 1
    e = [np.abs(p - q) for p, q in zip(a, b)]; ok(len(a) == len(b) == 2 and all(cale(p, q) for p, q in zip(a, b)) and e[0][:330].mean() < .2 and e[1][600:].mean() < .2 and "format fini" in s and "format fini" not in s2, "PDF d'imprimeur : même image que le document déjà rogné (photo et aplats : écart moyen %.2f et %.2f niveau sur 15)" % (e[0][:330].mean(), e[1][600:].mean()))
    noir = d + "/noir.pdf"
    from reportlab.pdfgen import canvas; import pypdf
    c = canvas.Canvas(noir, pagesize=(401, 523))   # une page par rotation ; tout ce qui est hors du format fini est noir : aucun pixel ne doit en rester
    for rot in (0, 90, 180, 270): c.setTrimBox((33.3, 41.7, 361.1, 480.9)); c.setFillGray(0); c.rect(0, 0, 401, 523, stroke=0, fill=1); c.setFillGray(1); c.rect(33.3, 41.7, 327.8, 439.2, stroke=0, fill=1); c.setFillGray(0); c.rect(172, 220, 50, 80, stroke=0, fill=1); c.showPage()
    c.save(); w = pypdf.PdfWriter(clone_from=noir); assert all([round(float(v), 1) for v in g.trimbox] == [33.3, 41.7, 361.1, 480.9] for g in w.pages); [g.rotate(90 * k) for k, g in enumerate(w.pages)]; w.write(noir)
    for o in ([], ["--remplir"], ["--marges"], ["--tourner", "90"]):
        l4 = lots(noir, *o)[0]; assert len(l4) == 4
        for k, p in enumerate(l4):
            bord = np.concatenate([p[:3].ravel(), p[-3:].ravel(), p[:, :3].ravel(), p[:, -3:].ravel()]); assert p.min() == 0 and (p == 0).sum() > 5000 and bord.min() >= 14, (k, o, bord.min())
            l = np.nonzero((p < 8).any(0))[0]; h = np.nonzero((p < 8).any(1))[0]; assert (p[h[0]:h[-1] + 1, l[0]:l[-1] + 1] < 15).all(), (k, o)   # un seul rectangle noir : rien d'autre
    ok(True, "fond noir autour du format fini : aucune trace, pour 4 rotations et 4 options")
    for t in ((0, 0, 900, 900), (100, 100, 100, 100), (-20, -20, 300, 300), (300, 400, 700, 900)):
        D.magazine(d + "/t.pdf", trim=t, pages=1); D.magazine(d + "/u.pdf", trim=False, pages=1); p, s = lots(d + "/t.pdf"); assert (p[0] == lots(d + "/u.pdf")[0][0]).all() and "format fini" not in s, t
    ok(True, "TrimBox plus grande, vide, débordante ou décalée : page entière affichée")
    p = lots(d + "/imp.pdf", "--page-entiere", "--trame", "non")[0]; q = lots(d + "/u.pdf", "--trame", "non")[0]; ok((p[0] == q[0]).all() and "coupe" in B("--aide"), "--page-entiere : comme si la TrimBox n'existait pas")
    ok((lots(d + "/imp.pdf", E60_PANNE="trimbox")[0][0] == lots(d + "/u.pdf")[0][0]).all(), "macOS ne donne pas la TrimBox : page entière, sans erreur")
    # traits de coupe sans TrimBox
    D.magazine(d + "/u.pdf", trim=False); p, _ = lots(d + "/u.pdf", "--marges", "--trame", "non"); q, _ = lots(d + "/imp.pdf", "--marges", "--trame", "non"); ok(all(np.abs(x - y).mean() < .6 for x, y in zip(p, q)), "--marges sans TrimBox : presque la même image qu'avec")
    n = 0
    for t, bord in (((420, 595), 30), ((595, 842), 40), ((560, 600), 35), ((700, 640), 45)):
        D.magazine(d + "/v.pdf", trim=False, taille=t, bord=bord)
        for i in (1, 2):
            L_, H_ = t[0] + 2 * bord, t[1] + 2 * bord; k = min(600 / L_, 800 / H_); q = sans_traits(page_gris(d + "/v.pdf", i, round(L_ * k), round(H_ * k))); assert np.allclose(q["limite"], [bord / L_, bord / H_, 1 - bord / L_, 1 - bord / H_], atol=.004), (t, i, q); n += 1
    D.magazine(d + "/v.pdf", trim=False, taille=(300, 300), bord=35, pages=1); assert sans_traits(page_gris(d + "/v.pdf", 1, 600, 600))["limite"] == [0, 0, 1, 1]   # du texte dépasse des traits
    ok(True, "traits de coupe reconnus sur %d pages de 4 formats, avec ou sans fond perdu" % n)
    def feuille(f):
        im = Image.new("L", (600, 800), 255); g = ImageDraw.Draw(im); g.rectangle([150, 200, 450, 600], fill=90); f(g); return im
    def coins(g, sauf=(), dedans=False, decale=0):
        for i, (x, y, s, t) in enumerate(((50, 60, -1, -1), (550, 60, 1, -1), (50, 740, -1, 1), (550, 740, 1, 1))):
            if i in sauf: continue
            if dedans: s, t = -s, -t
            x2 = x + (decale if i == 3 else 0); g.line([x + s * 10, y, x + s * 28, y], fill=0); g.line([x2, y + t * 10, x2, y + t * 28], fill=0)
    plein = [0, 0, 1, 1]; R0 = sans_traits(feuille(coins)); assert np.allclose(R0["limite"], [50.5 / 600, 60.5 / 800, 550.5 / 600, 740.5 / 800]) and np.allclose(R0["boite"], [.25, .25, 451 / 600, 601 / 800]), R0
    cas = {"un coin manque": lambda g: coins(g, (2,)), "traits tournés vers l'intérieur": lambda g: coins(g, dedans=True), "coin mal aligné": lambda g: coins(g, decale=6),
           "cadre complet": lambda g: g.rectangle([20, 20, 580, 780], outline=0), "texte dans les coins": lambda g: [g.text(p, "12", fill=0) for p in ((20, 20), (560, 20), (20, 770), (560, 770))]}
    for nom, f in cas.items():
        im = feuille(f); q = sans_traits(im); v = np.nonzero(np.asarray(im) < 240); assert q["limite"] == plein and np.allclose(q["boite"], [v[1].min() / 600, v[0].min() / 800, (v[1].max() + 1) / 600, (v[0].max() + 1) / 800]), (nom, q)
    ok(True, "dans le doute, rien n'est rogné : " + ", ".join(cas))
    q = sans_traits(feuille(lambda g: (coins(g), g.text((250, 770), "Consigne importante", fill=0)))); ok(q["limite"] == plein and q["boite"][3] > .96, "texte isolé hors des traits de coupe : gardé")
    # tailles mélangées, page blanche
    c = canvas.Canvas(d + "/mel.pdf")
    for i, (l, h, t) in enumerate(((400, 500, (30, 30, 370, 470)), (600, 300, (25, 25, 575, 275)), (400, 500, None), (400, 500, (30, 30, 370, 470)))):
        c.setPageSize((l, h)); c.setTrimBox(t or (0, 0, l, h)); c.setFillGray(0)
        if i == 3: c.showPage(); continue
        c.rect(l / 2 - 20, h / 2 - 20, 40, 40, stroke=0, fill=1); c.rect(2, 2, 10, 10, stroke=0, fill=1); c.showPage()
    c.save(); p, s = lots(d + "/mel.pdf"); q, _ = lots(d + "/mel.pdf", "--marges"); ok(len(p) == 4 and (p[0][-60:, :60] == 15).all() and (p[1] < 8).sum() < 3000 and (p[2][-40:, :40] < 8).any() and (p[3] == 15).all() and (q[3] == 15).all() and "3 page(s) sur 4" in s and (q[0] < 8).sum() > 3 * (p[0] < 8).sum(), "tailles mélangées, TrimBox sur certaines pages, page toute blanche ; --marges par format")
    if os.path.exists(DEMO + "carnet_fictif.pdf"):
        p, s = lots(DEMO + "carnet_fictif.pdf", "--trame", "non"); q, _ = lots(DEMO + "carnet_fictif.pdf", "--page-entiere", "--marges", "--trame", "non"); ok(len(p) == 4 and "format fini" in s and all((z < 15).all() for z in (p[0][:, 18], p[0][:, 580], p[0][0, 18:581], p[0][799, 18:581])) and all(np.abs(x - y).mean() < .6 for x, y in zip(p, q)), "carnet de démonstration : couverture à bord perdu, traits de coupe reconnus aussi sans la TrimBox")

# ================= version 2 : commande =================
def version2():
    B = Banc("version2"); d = B.d; D.magazine(d + "/m.pdf", pages=5); D.carte(600, 800).save(d + "/carte.png"); D.paysage(1200, 1600, 2).save(d + "/photo.png"); pdf(d + "/d.pdf", 3)
    r = []
    for k in (1, 2, 3, 4):
        x = []
        for o in ([], ["--marges", "--pages", "2-4"]): s = B(d + "/m.pdf", *o, E60_PROCESSUS=k); x += B.lot(); assert s.count("Remarque") == 1, s
        r.append(x)
    ok(len(r[0]) == 8 and all(x == r[0] for x in r), "1, 2, 3 ou 4 processus : pages identiques, remarque dite une seule fois")
    s = B(d + "/m.pdf", E60_PANNE="parts", E60_PROCESSUS=3); ok(B.lot() == r[0][:5] and "reprise avec un seul" in s and "Affiché" in s, "un processus s'effondre : reprise complète avec un seul")
    s = B(d + "/m.pdf", "--mesure", SIM_COEURS=8); ok("(4 processus)" in s and "rendu" in s and "écriture" in s, "--mesure : détail par étape ; moitié des cœurs")
    ok("(1 processus)" in B(d + "/m.pdf", "--mesure", SIM_COEURS="rien"[:0] or 1), "un seul cœur : un processus")
    s = B(d + "/carte.png"); a = B.lot(); B(d + "/carte.png", "--trame", "non"); ok(a != B.lot() and "image en aplats" in s and "--trame oui" in s, "carte : teintes en quadrillage d'office, et dit ; --trame non le retire")
    B(d + "/carte.png", "--trame", "oui"); ok(a != B.lot(), "carte : --trame oui force")
    s = B(d + "/photo.png"); a = B.lot(); B(d + "/photo.png", "--trame", "oui"); ok(a == B.lot() and "aplats" not in s, "photo : tramée d'office, comme en version 1")
    B(d + "/m.pdf", "--trame", "oui", "--pages", "1"); a = B.lot(); B(d + "/m.pdf", "--trame", "non", "--pages", "1"); b = B.lot(); ok(len({a[0], b[0], r[0][0]}) == 3 and (R.deballer(b[0]) == R.deballer(r[0][0]))[400:].all(), "PDF : --trame oui, non et automatique, trois résultats ; même texte en non et en automatique")
    open(d + "/t.txt", "w").write("Bonjour la liseuse. " * 20); n = []
    for f in ([d + "/t.txt"], [d + "/d.pdf"], [d + "/carte.png"]):
        for c in ([], ["--contraste", "simple"], ["--contraste", "fort"]): B(*f, *c); n.append(R.deballer(B.lot()[0]).astype(int).sum())
    ok(all(n[i] > n[i + 1] > n[i + 2] for i in (0, 3, 6)), "--contraste simple et fort : texte, PDF et image, de plus en plus noirs")
    for a, m in ((["--contraste"], "attend une valeur"), (["--contraste", "moyen"], "simple ou fort"), (["--page-entiere"], "que les PDF")): assert m in B(d + "/carte.png", *a, code=2), a
    ok(True, "options nouvelles : erreurs de saisie expliquées")
    s = B("--etat", SIM_REPONSE="AFFICHE page 0/0"); ok("aucun document n'y est ouvert" in s and "page 0" not in s, "--etat : afficheur sans document")
    s = B(d + "/carte.png", code=1, SIM_REPONSE="AFFICHE REFUS : ecran", SIM_RCODE=1); ok("est resté" not in s and "Si un document était déjà affiché" in s, "refus : ne prétend plus qu'un affichage est resté")
    for m in ("client_loop: send disconnect: Broken pipe", "Timeout, server 192.0.2.7 not responding.", "Connection to 192.0.2.7 closed by remote host."):
        s = B("--arret", code=1, SIM_SSH=m); assert "a peut-être réussi" in s, s
        assert "peut-être réussi" not in B("--etat", code=1, SIM_SSH=m)
    for m in ("ssh: connect to host x port 22: Connection refused", "ssh: connect to host x port 22: Operation timed out", "x: Permission denied (publickey)."): assert "peut-être réussi" not in B("--arret", code=1, SIM_SSH=m)
    ok(True, "--arret coupé en route : dit que l'arrêt a pu réussir ; jamais si la connexion n'a pas eu lieu")
    ok("Wi-Fi se coupe" in B("--arret") and "Wi-Fi" in B("--aide") and "à la fin de chaque affichage" in B("--etat", code=1, SIM_SSH="ssh: connect to host x port 22: Operation timed out"), "Wi-Fi coupé en fin d'affichage : dit par --arret, l'aide et le message d'absence")
    pdf(d + "/long.pdf", 40)
    for sig in (signal.SIGINT, signal.SIGTERM, signal.SIGHUP):   # aucun processus de conversion ne doit survivre
        p = subprocess.Popen(["zsh", CMD, d + "/long.pdf"], env=B.env(E60_PROCESSUS=4), stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, stdin=subprocess.DEVNULL, start_new_session=True)
        for _ in range(200):
            if len(glob.glob(B.tmp + "/*/lot/p*.raw")) > 1: break
            time.sleep(.05)
        t = time.time(); os.killpg(p.pid, sig); p.wait(20); time.sleep(.5); reste = [l for l in subprocess.run(["ps", "-e", "-o", "pgid=,stat=,args="], capture_output=True, text=True).stdout.splitlines() if l.split()[0] == str(p.pid) and l.split()[1][0] != "Z"]
        assert time.time() - t < 5 and not reste and os.listdir(B.tmp) == [] and not B.restes(), (sig, reste)
        p = subprocess.Popen(["zsh", CMD, d + "/long.pdf"], env=B.env(E60_PROCESSUS=3, SIM_LENT=8), stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, stdin=subprocess.DEVNULL, start_new_session=True)
        time.sleep(1.5); vivants = lambda: [l for l in subprocess.run(["ps", "-e", "-o", "pgid=,stat=,args="], capture_output=True, text=True).stdout.splitlines() if l.split()[0] == str(p.pid) and l.split()[1][0] != "Z"]
        assert sum("part=" in l for l in vivants()) >= 3, vivants(); os.killpg(p.pid, sig); p.wait(20); time.sleep(.5); assert not vivants() and os.listdir(B.tmp) == [], (sig, vivants())   # processus occupés, sourds à Ctrl-C
    ok(True, "Ctrl-C pendant une conversion à 4 processus : tout s'arrête aussitôt, rien ne reste")

G = {"calcul": calcul, "commande": commande, "echecs": echecs, "web": web, "photos": photos, "gris": gris, "imprimeur": imprimeur, "version2": version2}
if __name__ == "__main__":
    q = sys.argv[1:]
    if len(q) == 1:
        T = tempfile.mkdtemp(prefix="essai_e60_"); t = time.time()
        try: G[q[0]](); print("== %s : %d essais réussis en %.0f s" % (q[0], nb, time.time() - t))
        finally: shutil.rmtree(T)
    else:
        l = [(g, subprocess.Popen([sys.executable, __file__, g], stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)) for g in q or G]; mauvais = 0
        for g, p in l: s = p.communicate()[0]; print("---- %s ----\n%s" % (g, s)); mauvais += p.returncode != 0
        a = open(CMD).read(); b = open(MAC + "/src/logique.js").read() + open(MAC + "/src/mac.js").read(); mauvais += b not in a
        print("Envoyer_E60.command à jour de src/ :", b in a); print("TOUT EST BON" if not mauvais else "%d GROUPE(S) EN ÉCHEC" % mauvais); sys.exit(mauvais > 0)
