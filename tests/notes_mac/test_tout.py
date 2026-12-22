#!/usr/bin/env python3
"""Essais sans Mac : rendu compare a traits2png.py, documents relus par d'autres logiciels, et
commande complete executee avec zsh et de faux outils macOS (simulateurs/).
  python3 test_tout.py [dossier de .traits supplementaires ...]"""
import glob, hashlib, io, json, os, random, shutil, subprocess, sys, tempfile, zipfile, zlib
ICI = os.path.dirname(os.path.abspath(__file__)); RACINE = os.path.join(os.path.dirname(os.path.dirname(ICI)), "tools", "convertir_notes_mac")
sys.path.insert(0, os.path.dirname(RACINE)); sys.dont_write_bytecode = True
import traits2png, docx, pypdf
from PIL import Image
T = tempfile.mkdtemp(prefix="essai_mac_"); CMD = os.path.join(RACINE, "Convertir_Notes_E60.command")
nb = 0
def ok(c, m):
    global nb
    if not c: print("ECHEC :", m); sys.exit(1)
    nb += 1; print("ok   ", m)
def node(code, *a, drapeaux=()):
    r = subprocess.run(["node", *drapeaux, "-e", "const L=require(%s),fs=require('fs'),a=process.argv.slice(1);" % json.dumps(RACINE + "/src/logique.js") + code, "--", *a], capture_output=True)
    if r.returncode: print(r.stderr.decode()[-1500:]); sys.exit(1)
    return r.stdout.decode()

# ---- 1. lecture et rendu, au pixel pres ----
def ecrire_traits(ch, graine, fin=True, coupe=0):
    r = random.Random(graine); o = "E60-TRAITS 1\nPAGE 600 744 DPI 167 CREE 1 MODIFIE 2\n# commentaire\n"; n = 25
    for i in range(n):
        g = int(i % 6 == 5); x, y = r.randrange(-3, 603), r.randrange(-3, 747); k = r.choice([1, 2, 3, 40])
        o += "T %d %d %d\n" % (g, r.choice([24, 48]) if g else r.choice([1, 3, 5, 9]), k)
        for j in range(k):
            o += "%d %d %d %d\n" % (x, y, r.randrange(1024), j * 7); x += r.randrange(-9, 12); y += r.randrange(-9, 10)
    o += "FIN %d\n" % n if fin else ""
    with open(ch, "w") as f: f.write(o[:len(o) - coupe])
pages = []
for i, (fin, coupe) in enumerate([(1, 0), (1, 0), (0, 0), (0, 3), (0, 40)]):
    pages.append("%s/r%d.traits" % (T, i)); ecrire_traits(pages[-1], i, fin, coupe)
for d in sys.argv[1:]: pages += sorted(glob.glob(d + "/**/*.traits", recursive=True))
ident = ecarts = refus = 0
for p in pages:
    try: traits2png.lire(p)
    except ValueError:   # fichier abime : les deux lecteurs doivent le refuser
        node("try{L.lireTraits(L.latin1(fs.readFileSync(a[0])))}catch(e){process.exit(0)}process.exit(1)", p); refus += 1; continue
    for e in ((2, 4) if os.path.getsize(p) < 1e6 else (4,)):
        node("const p=L.lireTraits(L.latin1(fs.readFileSync(a[0])));fs.writeFileSync(a[1],L.png(L.rendre(p,+a[2],2)))", p, T + "/js.png", str(e))
        la, ha, dpi, tr, _ = traits2png.lire(p); l, h, img = traits2png.rendre(la, ha, tr, e, 2)
        im = Image.open(T + "/js.png"); im.load()
        if (im.size, im.tobytes()) == ((l, h), bytes(img)): ident += 1
        else: ecarts += 1; print("   ecart", p, e, sum(x != y for x, y in zip(im.tobytes(), bytes(img))), "pixels")
ok(ecarts == 0, "rendu identique au pixel pres a traits2png.py : %d rendus de %d pages (%d fichiers abimes refuses des deux cotes)" % (ident, len(pages) - refus, refus))
b = node("const p=L.lireTraits(L.traitsEssai());for(const e of [1,2,3,4])for(const m of [0,.15]){const r=L.rendre(p,e,2,3,m);fs.writeFileSync(a[0]+e+m+'.png',L.png(r))}console.log(p.complet,p.traits.length)", T + "/v")
ok(b.startswith("true"), "page d'essai du diagnostic valide")
ok(Image.open(T + "/v20.15.png").size == (1560, 2 * (744 + 2 * 112)), "marges et echelles : dimensions justes")

# ---- 2. compression et codage ----
node(r"""const z=require('zlib');let g=1;const h=()=>g=(g*48271)%2147483647;
for(let i=0;i<300;i++){const n=h()%9000,b=new Uint8Array(n);let v=0;for(let j=0;j<n;j++){if(h()%(1+i%40)===0)v=h()%256;b[j]=v}
 const c=L.zlib(b,[1,601,2401,30000,40000][i%5]);if(Buffer.compare(z.inflateSync(c),Buffer.from(b)))throw i;
 if(L.base64(b)!==Buffer.from(b).toString('base64')||Buffer.compare(Buffer.from(L.deBase64(L.base64(b))),Buffer.from(b)))throw 'b64'}
const s='aé€œ\u{1F600}\u0301 fin';if(Buffer.from(L.utf8(s)).toString()!==s||L.deUtf8(L.utf8(s))!==s)throw 'utf8'""")
ok(True, "deflate relu par zlib, base64 et UTF-8 : 300 cas aleatoires")

# ---- 3. ordre de lecture, doutes, erreurs ----
node(r"""const A=require('assert').strict,F=(s,x,y,l,h,c)=>({texte:s,x,y,l,h:h||.04,conf:c??1});
const t=f=>L.textePage(L.ordonner(f));
A.equal(t([F('monde',.5,.105,.2),F('ligne deux',.1,.16,.4),F('Bonjour',.1,.1,.3)]),'Bonjour monde\nligne deux\n');
A.equal(t([F('c',.1,.36,.4),F('a',.1,.1,.4),F('b',.1,.16,.4),F('d',.1,.42,.4),F('e',.1,.48,.4)]),'a\nb\n\nc\nd\ne\n');
// ligne qui descend : trois morceaux decales
A.equal(t([F('un',.05,.10,.2),F('deux',.3,.115,.2),F('trois',.55,.13,.2),F('dessous',.05,.165,.3)]),'un deux trois\ndessous\n');
A.equal(t([]),'');A.equal(t([F('  ',0,0,1)]),'');A.equal(t([F('e\u0301te\u0301\u0007 x',0,0,1)]),'été x\n');
A.deepEqual(L.motsDifferents('le chat gris dort','le chien gris dort'),['chat']);
A.deepEqual(L.motsDifferents('a b','a b'),[]);
A.deepEqual(L.motsAVerifier({texte:"L'eau 12 de lapun",conf:1}),['lapun']);
A.deepEqual(L.erreurs('LE CHAT\n\ndort','le chat dort'),{n:0,sur:12,taux:0});
A.equal(L.erreurs("l’eau","l'eua").n,2);A.equal(L.erreurs('','abcd').taux,100);
const f=L.sansMarge({x:(.2+.15)/1.3,y:(.3+.15)/1.3,l:.4/1.3,h:.1/1.3},.15);A.ok(Math.abs(f.x-.2)+Math.abs(f.y-.3)+Math.abs(f.l-.4)+Math.abs(f.h-.1)<1e-9);
A.throws(()=>L.lireTraits('autre'));A.throws(()=>L.lireTraits('E60-TRAITS 1\nPAGE 99999 9 DPI 1\n'),/dimensions/)""")
ok(True, "ordre de lecture, paragraphes, mots douteux, taux d'erreur, marges")

# ---- 4. commande complete avec zsh ----
VOL = T + "/Volumes"; LIS = VOL + "/LISEUSE/Notes_E60"; BASE = T + "/Dossier avec espaces é"; os.makedirs(LIS); os.mkdir(VOL + "/Autre")
SIM = T + "/vision.json"
VIS = [dict(s=["Le lapun & <moi>", "Le lapin & <moi>", "Le lapin & moi"], c=.3, x=.1, y=.1, l=.6, h=.05), dict(s=["mange à 12 €."], c=1, x=.1, y=.17, l=.4, h=.05), dict(s=["Cœur"], c=1, x=.1, y=.4, l=.2, h=.05)]
json.dump({"": VIS, "sans": [dict(VIS[0], s=["Le lapin & <moi>"], c=.5)] + VIS[1:]}, open(SIM, "w"))
def png_page(n, traits=None):   # comme la liseuse : gris 4 bits
    la, ha, _, tr, _ = traits2png.lire(traits or LIS + "/page-%04d.traits" % n); l, h, img = traits2png.rendre(la, ha, tr, 1, 1)
    q = bytes((img[i] >> 4) << 4 | img[i + 1] >> 4 for i in range(0, l * h, 2)); r = b"".join(b"\0" + q[y * 300:y * 300 + 300] for y in range(h))
    def bl(t, d): return len(d).to_bytes(4, "big") + t + d + zlib.crc32(t + d).to_bytes(4, "big")
    open(LIS + "/page-%04d.png" % n, "wb").write(b"\x89PNG\r\n\x1a\n" + bl(b"IHDR", l.to_bytes(4, "big") + h.to_bytes(4, "big") + b"\x04\0\0\0\0") + bl(b"IDAT", zlib.compress(r)) + bl(b"IEND", b""))
def lancer(*a, code=0, panne=""):
    env = dict(os.environ, NOTES_E60_TEST_PATH=ICI + "/simulateurs:" + os.path.dirname(shutil.which("node")) + ":" + os.path.dirname(sys.executable), NOTES_E60_TEST_VOLUMES=VOL, SIM_VISION=SIM, SIM_PANNE=panne, HOME=T, TMPDIR=T)
    r = subprocess.run(["zsh", CMD, "--dossier", BASE, *a], capture_output=True, text=True, env=env, stdin=subprocess.DEVNULL)
    if r.returncode != code: print(r.stdout, r.stderr); ok(False, "code %d au lieu de %d : %s" % (r.returncode, code, a))
    if glob.glob(T + "/notes_e60.*"): ok(False, "dossier temporaire oublie")
    return r.stdout + r.stderr
def empreinte(d): return {f: (hashlib.md5(open(f, "rb").read()).hexdigest(), os.stat(f).st_mtime_ns) for f in glob.glob(d + "/**", recursive=True) if os.path.isfile(f)}
for i in (1, 2): ecrire_traits(LIS + "/page-%04d.traits" % i, 10 + i); png_page(i)
png_page(3, LIS + "/page-0001.traits")                        # page sans .traits
for n in ("page-0004.traits.tmp", "._page-0001.png", "page-0001.traits.abime"): open(LIS + "/" + n, "w").write("x")
avant = empreinte(LIS)
s = lancer(); R = BASE + "/Resultats/"
ok("3 page(s), 3 nouvelle(s)" in s and "converties : 3" in s, "premiere conversion de 3 pages")
ok("variante : « Le lapin & <moi> »" in s and "lapun -> lapin / lapon" in s and "mots douteux : lapun, <moi>" in s, "resume : variantes, mots douteux, suggestions")
ok(open(R + "page-0001.txt", encoding="utf-8").read() == "Le lapun & <moi>\nmange à 12 €.\n\nCœur\n", "txt fidele, non corrige, paragraphes")
ok(open(R + "Toutes_les_notes.txt", encoding="utf-8").read().count("----- Page") == 3, "texte regroupe")
ok(empreinte(LIS) == avant, "liseuse inchangee (contenu et dates)")
ok(len(os.listdir(BASE + "/Pages_liseuse")) == 5, "copie : seulement les vraies pages")
def docx_ok(ch, n, com):
    z = zipfile.ZipFile(ch); assert z.testzip() is None
    d = docx.Document(ch); t = [p.text for p in d.paragraphs]
    assert len(d.inline_shapes) == n and "Le lapun & <moi>\nmange à 12 €." in t and t[0] == "Page 1", t
    assert ("word/comments.xml" in z.namelist()) == com
    for i in range(n): Image.open(io.BytesIO(z.read("word/media/page%d.png" % (i + 1)))).load()
docx_ok(R + "page-0001.docx", 1, False); docx_ok(R + "Toutes_les_notes.docx", 3, False); ok(True, "docx relus par python-docx")
def pdf_ok(ch, n):
    p = pypdf.PdfReader(ch, strict=True); assert len(p.pages) == n
    r = subprocess.run(["pdftotext", "-layout", ch, "-"], capture_output=True, text=True); assert not r.stderr and "Le lapun & <moi>" in r.stdout and "12 €" in r.stdout and "Cœur" in r.stdout, r
    r = subprocess.run(["pdftoppm", "-r", "80", "-png", ch, T + "/pdf"], capture_output=True, text=True); assert not r.stderr, r.stderr
pdf_ok(R + "page-0001.pdf", 1); pdf_ok(R + "page-0003.pdf", 1); pdf_ok(R + "Toutes_les_notes.pdf", 3); ok(True, "pdf relus par pypdf strict, pdftotext et pdftoppm ; texte cherchable")
bb = subprocess.run(["pdftotext", "-bbox", R + "page-0001.pdf", "-"], capture_output=True, text=True).stdout
x = [float(l.split('xMin="')[1].split('"')[0]) for l in bb.split("\n") if ">Cœur<" in l][0]; X = [float(l.split('xMax="')[1].split('"')[0]) for l in bb.split("\n") if ">Cœur<" in l][0]
ok(abs(x - (28 + .1 * 539.28)) < 1 and abs(X - (28 + .3 * 539.28)) < 1.5, "pdf : texte invisible a la place de l'ecriture")
av = empreinte(R); s = lancer()
ok("déjà à jour : 3" in s and empreinte(R) == av, "relance : rien n'est refait")
open(R + "page-0001.txt", "w").write("corrigé à la main"); s = lancer()
ok(open(R + "page-0001.txt").read() == "corrigé à la main", "correction de l'utilisateur conservee")
ancien = open(LIS + "/page-0001.traits", "rb").read(); ecrire_traits(LIS + "/page-0001.traits", 77); png_page(1); s = lancer()
V = os.listdir(BASE + "/Anciennes_versions")
ok("1 modifiée(s)" in s and "converties : 1" in s and len(V) == 3, "page modifiee : une seule reconversion")
ok(ancien in [open(BASE + "/Anciennes_versions/" + f, "rb").read() for f in V if f.endswith(".traits")] and
   "corrigé à la main" in [open(BASE + "/Anciennes_versions/" + f).read() for f in V if "_modifie_" in f], "ancienne page et texte corrige gardes")
for g in (78, 79):
    ecrire_traits(LIS + "/page-0001.traits", g); os.utime(LIS + "/page-0001.traits", (1e9, 1e9)); s = lancer()
ecrire_traits(LIS + "/page-0001.traits", 80); s = lancer()
ok(len([f for f in os.listdir(BASE + "/Anciennes_versions") if f.endswith(".traits")]) == 4, "versions de meme date : aucune ecrasee")
s = lancer("--marquer", "--reglage", "n"); docx_ok(R + "page-0001.docx", 1, True); docx_ok(R + "Toutes_les_notes.docx", 3, True)
ok(open(R + "page-0001.txt").read().startswith("Le lapun"), "--marquer : commentaires valides ; reglage N accepte")
pdf_ok(R + "page-0001.pdf", 1); bb2 = subprocess.run(["pdftotext", "-bbox", R + "page-0001.pdf", "-"], capture_output=True, text=True).stdout
ok(abs(float([l for l in bb2.split("\n") if ">Cœur<" in l][0].split('xMin="')[1].split('"')[0]) - x) < 1, "positions justes malgre les marges")
if shutil.which("soffice"):
    for f in ("Toutes_les_notes", "page-0002"):
        subprocess.run(["soffice", "-env:UserInstallation=file://" + T + "/lo", "--headless", "--convert-to", "pdf", "--outdir", T + "/lo_" + f, R + f + ".docx"], capture_output=True)
        t = subprocess.run(["pdftotext", T + "/lo_" + f + "/" + f + ".pdf", "-"], capture_output=True, text=True).stdout
        ok("Le lapun & <moi>" in t and "Page 2" in t, "docx ouvert par LibreOffice : " + f)
av = empreinte(R); s = lancer("--comparer", "1", "--attendu", "le LAPIN & <moi> mange à 12 €. cœur"); print(s)
ok(empreinte(R) == av and s.index("  B    0.0 %") < s.index("  A    2.9 %"), "--comparer : taux d'erreur sans casse, resultats non touches")
ok("BE " in s and s.count("ÉCHEC") == 0, "--comparer : lectures cote a cote")
s = lancer("--comparer", "3"); ok("D  sans objet" in s and "--attendu" in s, "--comparer sans .traits ni texte attendu")
s = lancer("--refaire", panne="boite"); ok("positions des lignes" not in s and open(R + "page-0001.txt").read().startswith("Le lapun"), "boundingBox : acces de secours")
s = lancer("--refaire", panne="ortho"); ok("correcteur orthographique indisponible" in s and "converties : 3" in s, "correcteur absent : conversion quand meme")
s = lancer("--refaire", panne="hd"); ok("essai avec l'image de la liseuse" in s and "converties : 3" in s, "rendu refuse par Vision : repli sur l'image agrandie")
av = empreinte(R); s = lancer("--refaire", panne="vision", code=1); ok("échecs : 3" in s and empreinte(R) == av, "Vision en panne : echec annonce, anciens resultats gardes")
s = lancer("--diagnostic"); print(s); ok("[ECHEC]" not in s and "réussi(s) sur 20" in s, "diagnostic complet")
s = lancer("--diagnostic", panne="vision", code=1); ok("[ECHEC] 11." in s and "[ OK  ] 10." in s, "diagnostic : designe l'appel en panne")
shutil.move(VOL + "/LISEUSE", T + "/debranchee"); s = lancer(); ok("Liseuse non trouvée" in s, "liseuse debranchee : travail sur les copies")
os.makedirs(VOL + "/a/Notes_E60"); os.makedirs(VOL + "/b/Notes_E60"); s = lancer(code=2); ok("--source" in s, "deux volumes : choix demande")
for a in (["--inconnue"], ["--reglage", "Z"], ["--comparer", "x"], ["--source"]): lancer(*a, code=2)
ok("USAGE" in lancer("--aide"), "options")
print("%d essais reussis" % nb); shutil.rmtree(T)
