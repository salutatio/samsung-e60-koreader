"""Essais de l'affichage direct dans une vraie machine virtuelle : noyau 2.6.29.4, BusyBox 1.14.3 et
glibc de la liseuse, dropbear de l'E60, VRAI pilote du stylet, faux ecran et faux boutons (noyau/).
Le client est l'OpenSSH de cette machine (ssh et scp -O).
Usage : python3 essais.py BANC [groupe...]      (BANC : voir construire_banc.sh)
Les groupes sont independants et tournent en parallele, une machine virtuelle chacun."""
import concurrent.futures as cf, hashlib, os, random, re, shutil, struct, subprocess, sys, time
sys.dont_write_bytecode = True
ICI = os.path.dirname(os.path.abspath(__file__))
DEPOT = os.environ.get("DEPOT", os.path.abspath(os.path.join(ICI, "../..")))
COMMANDE_MAC = os.environ.get("COMMANDE_MAC", DEPOT + "/tools/envoyer_mac/Envoyer_E60.command")
SIMULATEURS_MAC = os.environ.get("SIMULATEURS_MAC", DEPOT + "/tests/envoyer_mac/simulateurs")
sys.path.insert(0, DEPOT + "/tests/ssh")
from vm import VM

BANC = os.path.abspath(sys.argv[1])
S = "sh /home/E60/lancer_affiche.sh"
T = "/tmp/affiche_e60"
FONCTIONS = r"""
ls() { command ls --color=never "$@"; }
pp() { for x in /proc/[0-9]*; do read a b c d <$x/stat || continue; [ "$b" = "($1)" ] && [ $c != Z ] && echo -n "$a "; done 2>/dev/null; }
nl_() { grep -c . /dev/journal_ecran; }
tenus() { for x in /proc/[0-9]*; do ls -l $x/fd $x/cwd $x/exe 2>/dev/null | grep -- '-> /home' ; grep /home $x/maps 2>/dev/null; done; }
"""
REL = "( cd /usr/local/Trolltech/QtEmbedded-4.5.1-arm/bin && exec ./MainApp -qws ) </dev/null >/dev/null 2>&1 &"

def page(graine):
    """page quelconque, tous les niveaux de gris, bords compris"""
    return random.Random(graine).randbytes(240000)
def m5(p): return hashlib.md5(p).hexdigest()

class Banc:
    def __init__(self, nom, port):
        self.port, self.lignes, self.ko, self.nb, self.t_ev = port, [], 0, 0, 0
        self.d = f"{BANC}/vm_{nom}"; shutil.rmtree(self.d, ignore_errors=True); os.makedirs(self.d, mode=0o700)
        self.v = VM(f"{BANC}/zImage", f"{BANC}/initrd.gz", self.d, ssh=port, telnet=port + 1)
        self.v.sh(FONCTIONS)
        k = f"{self.d}/cle"
        subprocess.run(["ssh-keygen", "-q", "-N", "", "-t", "ed25519", "-f", k], check=True)
        self.opt = ["-F", "none", "-i", k, "-o", "IdentitiesOnly=yes", "-o", f"UserKnownHostsFile={self.d}/kh",
                    "-o", "StrictHostKeyChecking=accept-new", "-o", "BatchMode=yes", "-o", "ConnectTimeout=20"]
        self.v.sh("ajout_hasard; mkdir -p /tmp/cles; chmod 700 /tmp/cles; echo '%s' >/tmp/cles/authorized_keys; chmod 600 /tmp/cles/authorized_keys; "
                  "/essai/dropbearkey -t ed25519 -f /tmp/cle_hote >/dev/null 2>&1; "
                  "setsid nohup /essai/dropbear -F -e -K 30 -p 22 -r /tmp/cle_hote -D /tmp/cles -P /tmp/dropbear.pid </dev/null >/tmp/dropbear.log 2>&1 &"
                  % open(k + ".pub").read().strip())
        time.sleep(1)
    def sh(self, c, d=90): return self.v.sh(c, d)[0]
    def ssh(self, c, delai=120):
        t = time.time()
        r = subprocess.run(["ssh", *self.opt, "-p", str(self.port), "root@127.0.0.1", c], stdin=subprocess.DEVNULL, capture_output=True, timeout=delai)
        r.duree = time.time() - t; r.txt = r.stdout.decode("utf-8", "replace").strip(); r.fin = r.txt.split("\n")[-1]
        return r
    def cmd(self, c): return self.ssh(f"{S} {c}")
    def dit(self, nom, ok, detail=""):
        self.nb += 1; self.ko += not ok
        self.lignes.append(("OK    " if ok else "ECHEC ") + nom + (f"  [{detail}]" if detail or not ok else ""))
    def lot(self, id_, pages, md5=None, noms=None, extra=None):
        """copie un lot avec scp -O, comme l'ordinateur ; rend le code de scp"""
        d = f"{self.d}/envoi.{id_}"; shutil.rmtree(d, ignore_errors=True); os.makedirs(d)
        noms = noms or [f"p{i:04d}.raw" for i in range(1, len(pages) + 1)]
        for n, p in zip(noms, pages): open(f"{d}/{n}", "wb").write(p)
        if md5 is None: md5 = "".join(f"{m5(p)}  {n}\n" for n, p in zip(noms, pages))
        if md5 is not False: open(f"{d}/lot.md5", "w", newline="").write(md5)
        for n, c in (extra or {}).items(): open(f"{d}/{n}", "wb").write(c)
        self.sh("mkdir -p /tmp/affiche")
        return subprocess.run(["scp", "-O", "-q", "-r", *self.opt, "-P", str(self.port), d, "root@127.0.0.1:/tmp/affiche/"],
                              stdin=subprocess.DEVNULL, capture_output=True).returncode
    def montrer(self, id_): return self.cmd(f"montrer {id_}")
    def panneau(self): return self.sh("md5sum /dev/panneau").split()[0]
    def montre(self, p): return self.panneau() == m5(p)
    def touche(self, code, valeurs=(1, 0), ecart=200):
        """evenements evdev, sans EV_SYN, comme le clavier de l'E60"""
        b = b""
        for x in valeurs:
            self.t_ev += ecart; b += struct.pack("<IIHHi", 100 + self.t_ev // 1000, self.t_ev % 1000 * 1000, 1, code, x)
        return "printf '%s' | cat >/dev/input/event0" % "".join(f"\\{o:03o}" for o in b)
    def appui(self, code, attente=1.8, **kw): self.sh(self.touche(code, **kw)); time.sleep(attente)
    def dessins(self): return int(self.sh("nl_") or 0)
    def etat(self): return self.sh(f"{S} etat")
    def pid(self, n): return self.sh(f"pp {n}").split()
    def lancements(self): return self.sh("cat /tmp/lancements").split("\n")
    def attendre(self, cond, delai=40):
        fin = time.time() + delai
        while time.time() < fin:
            if cond(): return True
            time.sleep(0.5)
        return False
    def fini(self): return self.attendre(lambda: not self.sh(f"readlink {T}/service") and len(self.pid("MainApp")) == 1)
    def retour(self, quoi, n=2):
        ok = self.fini(); l = self.lancements(); sans = lambda x: re.sub(r"pid=\d+", "", x)
        self.dit(f"{quoi} : MainApp relance une seule fois", ok and len(l) == n, "" if ok and len(l) == n else f"{len(l)} lancements, attendu {n}")
        self.dit(f"{quoi} : environnement et dossier de MainApp intacts, verrous rendus, afficheur parti",
                 sans(l[-1]) == sans(l[0]) and self.sh(f"ls /tmp/lancer_koreader.pid {T}/commande {T}/a_relancer 2>/dev/null") == "" and not self.pid("affiche_e60"),
                 "" if sans(l[-1]) == sans(l[0]) else l[-1])
    def wifi(self): time.sleep(3); self.sh("kill -USR1 $(pp MainApp)"); time.sleep(1)   # apres la coupure faite par MainApp a son demarrage
    def demarrer(self): return self.cmd("demarrer")
    def bilan(self, stricte):
        j = [l for l in self.sh("cat /dev/journal_ecran").split("\n") if l]
        ok = re.compile(r"par=affiche_e60 type=0 zone=0,0,600x800 dfmt=2 erase=1 async=0 mainapp=0/" + ("0" if stricte else r"\d") + " superpose=0")
        m = [l for l in j if not ok.search(l)]
        self.dit(f"REGLE : {len(j)} dessins, tous eFULL, aucun superpose, aucun " + ("pendant que" if stricte else "commence pendant que") + " MainApp tourne", not m, m[0] if m else "")

A, B, C, D = (page(i) for i in "ABCD")
REFUS = "AFFICHE REFUS : "

def g_affichage(b):
    r = b.cmd("etat"); b.dit("etat avant tout : AFFICHE ARRETE, code 0", r.fin == "AFFICHE ARRETE" and r.returncode == 0, r.fin)
    r = b.demarrer(); b.dit("demarrer : AFFICHE PRET, code 0, ssh rend la main", r.fin == "AFFICHE PRET" and r.returncode == 0, f"{r.duree:.0f} s")
    b.dit("MainApp arrete, afficheur lance", not b.pid("MainApp") and len(b.pid("affiche_e60")) == 1)
    e = b.ssh("cat /dev/panneau").stdout; open(f"{BANC}/attente.raw", "wb").write(e)
    b.dit("ecran d'attente : blanc avec un texte", len(e) == 240000 and 0.9 < e.count(255) / 240000 < 1)
    r = b.cmd("etat"); b.dit("etat sans document : AFFICHE page 0/0, code 0 (precision 6)", r.fin == "AFFICHE page 0/0" and r.returncode == 0, r.fin)
    b.dit("scp -O du lot (3 pages)", b.lot("doc-1_a", [A, B, C]) == 0)
    r = b.montrer("doc-1_a"); b.dit("montrer : AFFICHE OK 3, code 0", r.fin == "AFFICHE OK 3" and r.returncode == 0, f"{r.fin}, {r.duree:.1f} s")
    b.dit("page 1 : les 240000 octets exacts a l'ecran", b.montre(A) and b.etat() == "AFFICHE page 1/3")
    P = [A, B, C]; i = 1
    for nom, code, sens in [("Page suivante", 11, 1), ("Page precedente", 19, -1), ("Bas", 34, 1), ("Droite", 26, 1), ("Haut", 2, -1), ("Gauche", 18, -1)]:
        n = b.dessins(); b.appui(code); i += sens
        b.dit(f"{nom} : page {i}, pixels exacts, un seul rafraichissement", b.montre(P[i - 1]) and b.etat() == f"AFFICHE page {i}/3" and b.dessins() == n + 1, b.etat())
    n = b.dessins(); b.appui(19, 1); b.dit("premiere page, Page precedente : rien", b.dessins() == n and b.montre(A))
    n = b.dessins(); b.appui(10); b.dit("Entree : rafraichissement complet de la meme page", b.dessins() == n + 1 and b.montre(A))
    n = b.dessins()
    for c in (1, 9, 25, 150, 17): b.appui(c, 0.1)
    time.sleep(0.5); b.dit("Volume, Menu, Marche/arret : sans effet", b.dessins() == n and b.montre(A))
    n = b.dessins(); b.appui(11, 2, valeurs=(1, 2, 2, 2, 2, 0)); b.dit("touche maintenue : une seule page", b.etat() == "AFFICHE page 2/3" and b.dessins() == n + 1)
    b.appui(19); n = b.dessins(); b.sh(b.touche(11, (1, 0, 1, 0), 10)); time.sleep(1.8)
    b.dit("rebond (20 ms) : une seule page", b.etat() == "AFFICHE page 2/3" and b.dessins() == n + 1, b.etat())
    b.appui(19); n = b.dessins(); b.sh(b.touche(10) + "; sleep 1; " + "; ".join([b.touche(10)] + [b.touche(11) for _ in range(4)])); time.sleep(3.5)
    b.dit("appuis pendant un rafraichissement : pas empiles, page finale directe", b.dessins() <= n + 3 and b.montre(C), f"{b.dessins() - n} rafraichissements pour 6 appuis")
    n = b.dessins(); b.appui(11, 1); b.dit("derniere page, Page suivante : rien", b.dessins() == n and b.montre(C))
    r = b.demarrer(); b.dit("demarrer pendant l'affichage : PRET, lot conserve", r.fin == "AFFICHE PRET" and b.montre(C) and b.etat() == "AFFICHE page 3/3")
    b.appui(3, 0); b.retour("Retour")
    b.dit("etat apres : AFFICHE ARRETE ; lots supprimes de /tmp", b.etat() == "AFFICHE ARRETE" and b.sh(f"ls -d {T}/lot.* /tmp/affiche/* 2>/dev/null") == "")
    b.appui(3, 0.1); n = b.dessins()
    b.lot("x2", [B]); r = b.montrer("x2"); b.dit("montrer demarre l'afficheur s'il le faut : un ecran blanc, puis la page", r.fin == "AFFICHE OK 1" and b.montre(B) and b.dessins() == n + 2, f"{r.fin}, {r.duree:.0f} s")
    b.appui(33, 0); b.retour("Accueil", 3)

def cas_refus(b):
    b.lot("bon", [A, B]); r = b.montrer("bon"); b.appui(11)
    ref, n = b.panneau(), b.dessins()
    b.dit("depart : lot de 2 pages, page 2", b.etat() == "AFFICHE page 2/2" and b.montre(B), r.fin)
    def cas(nom, id_, motif, prep=None):
        if prep: b.sh(prep)
        r = b.montrer(id_)
        ok = r.fin.startswith(REFUS) and motif in r.fin and r.returncode == 1 and b.panneau() == ref and b.dessins() == n and b.etat() == "AFFICHE page 2/2"
        reste = b.sh(f"ls -d {T}/verif.* /tmp/affiche/* 2>/dev/null; ls -d {T}/lot.* | wc -l").strip()
        b.dit(nom + " : refuse, affichage intact, lot efface", ok and reste == "1", r.fin[16:] if ok else f"{r.fin!r} {b.etat()} reste={reste!r}")
    return cas, "/tmp/affiche/envoi."
Banc.cas_refus = cas_refus

def g_refus(b):
    cas, G = b.cas_refus()
    for nom, id_ in [("ID vide", ""), ("ID avec /", "../bon"), ("ID avec point", "a.b"), ("ID de 33 caracteres", "a" * 33), ("ID accentue", "é"), ("ID avec espace", "'a b'"), ("ID avec commande", "'a;reboot'"), ("ID avec *", "'*'")]:
        cas(nom, id_, "ID invalide")
    cas("envoi absent", "rien", "absent")
    b.lot("a", [C]); cas("page tronquee", "a", "octets au lieu", f"dd if=/dev/zero of={G}a/p0001.raw bs=239999 count=1 2>/dev/null")
    b.lot("b", [C + b"x"]); cas("page trop longue", "b", "240001 octets")
    b.lot("c", [C, D], md5=f"{m5(C)}  p0001.raw\n{m5(C)}  p0002.raw\n"); cas("md5 faux", "c", "md5 different")
    b.lot("d", [C], md5=False); cas("lot.md5 absent", "d", "lot.md5 absent")
    b.lot("e", [C, D], md5=f"{m5(C)}  p0001.raw\n"); cas("lot.md5 incomplet", "e", "mal forme")
    b.lot("f", [C], md5=f"{m5(C)}  ../p0001.raw\n"); cas("chemin dans lot.md5", "f", "mal forme")
    b.lot("g", [C], md5=f"{m5(C)} p0001.raw\n"); cas("lot.md5 au format md5 -r (un espace)", "g", "mal forme")
    b.lot("h", [C, D], md5=f"{m5(C)}  p0001.raw\n" * 2); cas("page en double dans lot.md5", "h", "md5 different")
    b.cmd("arret"); b.retour("arret")

def g_refus2(b):
    cas, G = b.cas_refus()
    b.lot("i", [C, D], noms=["p0001.raw", "p0003.raw"]); cas("trou dans la numerotation", "i", "p0002.raw manque")
    b.lot("j", [C], noms=["p0000.raw"]); cas("numerotation depuis 0", "j", "p0001.raw manque")
    b.lot("k", [C], extra={"note.txt": b"x"}); cas("fichier en trop", "k", "nom de fichier inattendu")
    b.lot("l", [C], extra={".cache": b"x"}); cas("fichier cache en trop", "l", "nom de fichier inattendu")
    b.lot("m", [], md5=""); cas("aucune page", "m", "aucune page")
    b.lot("n", [C]); cas("page = lien symbolique", "n", "lien symbolique", f"mv {G}n/p0001.raw /tmp/page; ln -s /tmp/page {G}n/p0001.raw")
    b.lot("o", [C]); cas("lot.md5 = lien symbolique", "o", "lien symbolique", f"mv {G}o/lot.md5 /tmp/x.md5; ln -s /tmp/x.md5 {G}o/lot.md5")
    b.lot("p", [C]); cas("page = dossier", "p", "pas un fichier", f"mv {G}p/p0001.raw /tmp/page; mkdir {G}p/p0001.raw")
    b.lot("q", [C]); cas("page = FIFO", "q", "pas un fichier", f"mv {G}q/p0001.raw /tmp/page; mkfifo {G}q/p0001.raw")
    b.lot("r", [C]); cas("envoi = lien symbolique", "r", "est un lien", f"mv {G}r /tmp/ailleurs; ln -s /tmp/ailleurs {G}r")
    b.dit("liens refuses : leurs cibles ne sont pas touchees", b.sh("ls /tmp/ailleurs /tmp/page /tmp/x.md5").split() == ["/tmp/page", "/tmp/x.md5", "/tmp/ailleurs:", "lot.md5", "p0001.raw"], b.sh("ls /tmp/ailleurs /tmp/page /tmp/x.md5"))
    cas("61 pages", "s", "maximum 60", f"mkdir {G}s; i=101; while [ $i -le 161 ]; do echo >{G}s/p0$i.raw; i=$((i+1)); done; echo >{G}s/lot.md5")
    b.appui(19); b.dit("apres tous les refus : page precedente du bon lot", b.montre(A) and b.etat() == "AFFICHE page 1/2")
    b.cmd("arret"); b.retour("arret")

def g_remplacement(b):
    b.lot("un", [A, B, C]); b.montrer("un"); b.appui(11)
    b.lot("deux", [D]); r = b.montrer("deux")
    b.dit("remplacement : page 1 du nouveau lot, pixels exacts", r.fin == "AFFICHE OK 1" and b.montre(D) and b.etat() == "AFFICHE page 1/1", f"{r.duree:.1f} s")
    b.dit("ancien lot supprime", len(b.sh(f"ls -d {T}/lot.*").split()) == 1)
    b.lot("un", [C, B]); b.sh(b.touche(10)); r = b.montrer("un")
    b.dit("remplacement demande pendant un rafraichissement, ID deja utilise", r.fin == "AFFICHE OK 2" and b.montre(C), r.fin)
    b.lot("coupe", [D, A]); p = subprocess.Popen(["ssh", *b.opt, "-p", str(b.port), "root@127.0.0.1", f"{S} montrer coupe"], stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    time.sleep(0.7); p.kill(); p.wait(); ok = b.attendre(lambda: b.etat() == "AFFICHE page 1/2" and b.montre(D), 10)
    b.dit("connexion coupee pendant montrer : le lot s'affiche quand meme, rien ne traine", ok and b.sh(f"ls -d {T}/verif.* /tmp/affiche/* 2>/dev/null") == "")
    b.lot("v1", [A]); b.lot("v2", [B, A])
    with cf.ThreadPoolExecutor() as ex: r1, r2 = ex.map(b.montrer, ["v1", "v2"])
    e = b.etat(); b.dit("deux montrer simultanes : les deux OK, le dernier affiche entier", (r1.fin, r2.fin) == ("AFFICHE OK 1", "AFFICHE OK 2") and ((e == "AFFICHE page 1/1" and b.montre(A)) or (e == "AFFICHE page 1/2" and b.montre(B))), f"{r1.fin} / {r2.fin} / {e}")

def g_place(b):
    LIBRE = "df -k /tmp | tail -n 1 | awk '{print $(NF-2)}'"
    # pages fabriquees sur place (page A, 4 premiers octets = numero) : 14,4 Mo de scp seraient tres lents en emulation
    gros = [b"%04d" % i + A[4:] for i in range(1, 61)]; c = b.lot("modele", [A])
    G = "/tmp/affiche/envoi.gros"; b.sh(f"mkdir {G}; i=10001; while [ $i -le 10060 ]; do {{ echo -n ${{i#1}}; tail -c 239996 /tmp/affiche/envoi.modele/p0001.raw; }} >{G}/p${{i#1}}.raw; i=$((i+1)); done; cd {G}; md5sum p*.raw >lot.md5; cd /; rm -r /tmp/affiche/envoi.modele", 90)
    r = b.montrer("gros")
    b.dit("lot maximal de 60 pages (14,4 Mo)", c == 0 and r.fin == "AFFICHE OK 60" and b.montre(gros[0]), f"{r.fin}, {r.duree:.1f} s")
    b.sh("; ".join(b.touche(11) for _ in range(20))); b.sh("; ".join(b.touche(11) for _ in range(20))); b.sh("; ".join(b.touche(11) for _ in range(19)))
    time.sleep(3.5); b.dit("60e page : pixels exacts", b.montre(gros[59]) and b.etat() == "AFFICHE page 60/60", b.etat())
    pl = int(b.cmd("place").fin); b.dit("place avec 60 pages affichees : encore 60", pl == 60, str(pl))
    b.cmd("arret"); b.retour("arret avec 60 pages")

def g_plein(b):
    LIBRE = "df -k /tmp | tail -n 1 | awk '{print $(NF-2)}'"
    b.lot("un", [A, B]); b.montrer("un")
    b.sh("dd if=/dev/zero of=/tmp/bourre bs=1024 count=54000 2>/dev/null"); pl = int(b.cmd("place").fin); libre = int(b.sh(LIBRE))
    b.dit("place : 8 Mo de marge, lot affiche compris (precision 3)", 0 < pl < 60 and libre - 8192 - 240 < pl * 240 <= libre - 8192, f"{pl} pages pour {libre} Ko libres")
    b.lot("juste", [page(5000 + i) for i in range(pl)]); r = b.montrer("juste"); b.dit("un lot de la taille annoncee par place passe", r.fin == f"AFFICHE OK {pl}", r.fin)
    b.sh("dd if=/dev/zero of=/tmp/bourre2 bs=1024 count=65536 2>/dev/null"); n = b.dessins(); ref = b.panneau()
    b.dit("/tmp plein : place = 0", b.cmd("place").fin == "0" and b.sh(LIBRE) == "0")
    c = b.lot("plein", [A, B]); r = b.montrer("plein")
    b.dit("/tmp plein : transfert en echec, montrer refuse, affichage intact", c != 0 and r.fin.startswith(REFUS) and b.panneau() == ref and b.dessins() == n, r.fin)
    b.appui(11); b.dit("/tmp plein : les boutons marchent encore", b.montre(page(5001)) and b.etat() == f"AFFICHE page 2/{pl}", b.etat())
    r = b.cmd("arret"); b.dit("/tmp plein : arret", r.fin == "AFFICHE ARRETE" and r.returncode == 0); b.retour("arret, /tmp plein")
    b.sh("dd if=/dev/zero of=/tmp/bourre2 bs=1024 count=65536 2>/dev/null"); time.sleep(2); r = b.demarrer()
    b.dit("/tmp plein : demarrer refuse, MainApp pas touche", r.fin.startswith(REFUS) and r.returncode == 1 and len(b.lancements()) == 2 and len(b.pid("MainApp")) == 1, r.fin)

def g_precisions(b):
    b.dit("depart : /tmp/affiche n'existe pas", b.sh("ls -d /tmp/affiche 2>/dev/null") == "")
    r = b.cmd("place"); b.dit("place : 60, code 0, dossier cree (precision 5)", r.fin == "60" and r.returncode == 0 and b.sh("ls -d /tmp/affiche") == "/tmp/affiche", r.fin)
    b.lot("vieux", [A]); b.lot("vieux2", [A]); b.sh("mkdir /tmp/ailleurs; echo x >/tmp/ailleurs/x; ln -s /tmp/ailleurs /tmp/affiche/envoi.lien; date -s \"$(date -d @$(( $(date +%s) + 540 )) '+%Y-%m-%d %H:%M:%S' 2>/dev/null || awk 'BEGIN{print strftime(\"%Y-%m-%d %H:%M:%S\", systime()+540)}')\" >/dev/null")
    b.lot("moyen", [B]); b.lot("un", [B, C]); r = b.montrer("un")
    b.dit("envois de 9 min : conserves", r.fin == "AFFICHE OK 2" and set(b.sh("ls /tmp/affiche").split()) == {"envoi.vieux", "envoi.vieux2", "envoi.moyen", "envoi.lien"}, b.sh("ls /tmp/affiche; date"))
    b.sh("date -s \"$(awk 'BEGIN{print strftime(\"%Y-%m-%d %H:%M:%S\", systime()+180)}')\" >/dev/null")
    r = b.montrer("vieux"); b.dit("montrer traite un envoi de 12 min, efface les autres de plus de 10 min, garde celui de 3 min (precision 2)", r.fin == "AFFICHE OK 1" and b.montre(A) and b.sh("ls /tmp/affiche") == "envoi.moyen", r.fin + " reste : " + b.sh("ls /tmp/affiche"))
    b.dit("lien abandonne : efface sans toucher sa cible", b.sh("cat /tmp/ailleurs/x") == "x")
    b.dit("detache : session propre, SIGHUP ignore (precision 1)", b.sh(f"P=$(readlink {T}/service); awk -v p=$P '{{exit !($6 == p)}}' /proc/$P/stat && kill -HUP $P $(pp affiche_e60); sleep 1; {S} etat") == "AFFICHE page 1/1")
    b.dit("detache : entree et sorties sur /dev/null ou le journal", set(b.sh(f"for x in $(readlink {T}/service) $(pp affiche_e60); do ls -l /proc/$x/fd/0 /proc/$x/fd/1 /proc/$x/fd/2; done | sed 's/.*-> //'").split()) == {"/dev/null", f"{T}/journal"})
    b.cmd("arret"); b.retour("arret"); b.sh("mv /home/E60/affiche_e60 /home/x")
    b.lot("w", [A]); r = b.montrer("w"); b.dit("lot valide, afficheur absent : REFUS, code 1, lot efface, MainApp intact (precision 4)", r.fin.startswith(REFUS) and "absent" in r.fin and r.returncode == 1 and b.sh("ls /tmp/affiche; ls -d /tmp/affiche_e60/lot.* 2>/dev/null") == "envoi.moyen" and len(b.lancements()) == 2, r.fin)
    b.sh("head -c 5000 /home/x >/home/E60/affiche_e60"); b.lot("w", [A]); r = b.montrer("w"); b.dit("lot valide, afficheur abime : REFUS, code 1 (precision 4)", r.fin.startswith(REFUS) and r.returncode == 1, r.fin); b.retour("afficheur abime", 3)

def g_arrets(b):
    b.lot("a", [A]); b.montrer("a")
    r = b.cmd("arret"); b.dit("arret : AFFICHE ARRETE, code 0", r.fin == "AFFICHE ARRETE" and r.returncode == 0, f"{r.duree:.1f} s"); b.retour("arret")
    r = b.cmd("arret"); b.dit("arret quand rien ne tourne : AFFICHE ARRETE, MainApp intact", r.fin == "AFFICHE ARRETE" and len(b.lancements()) == 2)
    b.demarrer(); b.sh("kill -TERM $(pp affiche_e60)"); b.retour("SIGTERM a l'afficheur", 3)
    b.demarrer(); b.sh("kill -SEGV $(pp affiche_e60)"); b.retour("plantage de l'afficheur (SIGSEGV)", 4)
    b.demarrer(); b.sh(f"P=$(readlink {T}/service); kill -TERM $P; kill -TERM $P; kill -INT $P; sleep 1; kill -TERM $P"); b.retour("rafale de signaux au service", 5)

def g_secours(b):
    b.demarrer(); b.sh(f"kill -9 $(readlink {T}/service)"); b.retour("service tue par kill -9 : l'afficheur orphelin assure le secours")
    b.demarrer(); b.sh(f"kill -9 $(readlink {T}/service) $(pp affiche_e60)"); time.sleep(1)
    b.dit("service et afficheur tues : MainApp absent", not b.pid("MainApp"))
    r = b.cmd("arret"); b.dit("arret repare", r.fin == "AFFICHE ARRETE"); b.retour("kill -9 des deux, puis arret", 3)
    b.sh("echo 1 >/sys/module/faux_module/parameters/erreur"); r = b.demarrer(); b.dit("ecran en erreur : demarrer refuse", r.fin.startswith(REFUS) and r.returncode == 1, r.fin)
    b.sh("echo 0 >/sys/module/faux_module/parameters/erreur"); b.retour("ecran en erreur", 4)
    b.sh("mv /dev/input/event0 /dev/ev0"); r = b.demarrer(); b.sh("mv /dev/ev0 /dev/input/event0"); b.dit("boutons absents : demarrer refuse", r.fin.startswith(REFUS), r.fin); b.retour("boutons absents", 5)

def g_bloque(b):
    b.lot("a", [A, B]); b.montrer("a"); b.sh("echo 1 >/sys/module/faux_module/parameters/bloque"); b.appui(11, 1)
    r = b.cmd("arret"); b.dit("afficheur bloque dans le pilote : arret le signale, code 1", "bloque" in r.fin and r.returncode == 1, f"{r.fin} ({r.duree:.0f} s)")
    time.sleep(2); b.dit("MainApp n'est PAS relance (afficheur en etat D)", not b.pid("MainApp") and len(b.lancements()) == 1 and "D (" in b.sh("grep State /proc/$(pp affiche_e60 | tr -d ' ')/status"))
    r = b.demarrer(); b.dit("demarrer refuse aussi", "bloque" in r.fin and r.returncode == 1)
    b.sh("sh /home/E60/lancer_koreader.sh; sh /home/E60/lancer_notes.sh"); b.dit("KOReader et Notes refuses (verrou garde)", "deja en cours" in b.sh("cat /home/E60/koreader.log") and "deja en cours" in b.sh("cat /home/E60/notes.log"))
    b.sh("echo 0 >/sys/module/faux_module/parameters/bloque"); b.retour("pilote debloque")

def g_mainapp(b):
    b.lot("a", [A, B]); b.montrer("a"); n = b.dessins(); b.sh(REL)
    b.sh("sleep 1; " + b.touche(11)); t = b.attendre(lambda: not b.pid("affiche_e60"), 5)
    b.dit("MainApp revient (hors lanceur) : l'afficheur sort sans dessiner, meme avec une touche", t and b.dessins() == n)
    b.dit("aucun second MainApp", b.fini() and len(b.lancements()) == 2, f"{len(b.lancements())} lancements")
    b.sh("touch /tmp/ma_sourd; kill -9 $(pp MainApp); sleep 1; " + REL + " sleep 1"); r = b.demarrer()
    b.dit("MainApp ignore SIGTERM : kill -9 apres 5 s, puis PRET", r.fin == "AFFICHE PRET" and "kill -9" in b.sh(f"cat {T}/journal"), f"{r.fin}, {r.duree:.0f} s")
    b.sh("rm /tmp/ma_sourd"); b.cmd("arret"); b.dit("puis MainApp relance", b.fini() and len(b.lancements()) == 4)
    b.lot("c", [C, D]); b.montrer("c"); n = b.dessins(); b.sh(b.touche(11) + "; " + REL + " " + b.touche(19)); time.sleep(3)
    b.dit("MainApp revient pendant un rafraichissement : aucun autre ne part", b.dessins() <= n + 1 and b.attendre(lambda: not b.pid("affiche_e60"), 5), f"{b.dessins() - n} dessin(s)")
    l = b.sh("tail -n 1 /dev/journal_ecran"); b.dit("le temoin du banc voit bien MainApp (0 au debut de ce dessin, 1 a la fin)", "mainapp=0/1" in l, l)
    b.stricte = False       # le rafraichissement deja commence ci-dessus peut chevaucher le demarrage de MainApp

def g_verrous(b):
    def intact(nom, r, motif):
        ok = r.fin.startswith(REFUS) and motif in r.fin and r.returncode == 1 and len(b.lancements()) == 1 and len(b.pid("MainApp")) == 1 and b.dessins() == 0
        b.dit(nom + " : refuse, MainApp intact, aucun dessin", ok, r.fin[16:])
    b.sh("sleep 500 & echo $! >/tmp/lancer_koreader.pid"); b.lot("garde", [A]); intact("verrou de KOReader ou de Notes", b.montrer("garde"), "KOReader")
    b.dit("verrou d'autrui conserve", b.sh("cat /tmp/lancer_koreader.pid") != ""); b.sh("mv /tmp/lancer_koreader.pid /tmp/test_stylet.pid")
    intact("test_stylet.sh en cours", b.demarrer(), "test_stylet"); b.sh("mkdir /tmp/menu_demarrage.lock; mv /tmp/test_stylet.pid /tmp/menu_demarrage.lock/pid")
    intact("menu de demarrage en cours", b.demarrer(), "menu"); b.sh("rm -r /tmp/menu_demarrage.lock; cp /bin/udhcpc /tmp/luajit; /tmp/luajit & echo $! >/tmp/lj")
    intact("programme luajit sans verrou", b.demarrer(), "luajit"); b.sh("kill $(cat /tmp/lj)")
    b.sh("mv /home/E60/tsp2ev /home/x"); intact("tsp2ev absent", b.demarrer(), "tsp2ev absent"); b.sh("printf '#!/bin/sh\\nexit 0\\n' >/home/E60/tsp2ev")
    intact("MainApp pas en etat A", b.demarrer(), "etat A stable"); b.sh("printf '#!/bin/sh\\n[ -e /tmp/deja ] && exit 0; echo >/tmp/deja; exit 1\\n' >/home/E60/tsp2ev")
    intact("etat A instable", b.demarrer(), "etat A stable"); b.sh("mv /home/x /home/E60/tsp2ev; echo 99999 >/tmp/lancer_koreader.pid")
    with cf.ThreadPoolExecutor() as ex: r1, r2 = ex.map(lambda _: b.demarrer(), range(2))
    b.dit("verrou perime ignore ; double lancement simultane : un seul afficheur, deux PRET", r1.fin == r2.fin == "AFFICHE PRET" and len(b.pid("affiche_e60")) == 1 and b.dessins() == 1, f"{r1.fin} / {r2.fin}")
    b.sh("sh /home/E60/lancer_koreader.sh; sh /home/E60/lancer_notes.sh"); b.dit("lancer_koreader.sh et lancer_notes.sh refusent pendant l'affichage", "deja en cours" in b.sh("cat /home/E60/koreader.log") and "deja en cours" in b.sh("cat /home/E60/notes.log") and len(b.pid("affiche_e60")) == 1)
    b.sh("ln -s 99999 /tmp/affiche_e60/commande"); r = b.cmd("arret"); b.dit("verrou de commande perime : ignore", r.fin == "AFFICHE ARRETE"); b.retour("arret")

def g_deconnexion(b):
    b.wifi(); w = (b.pid("wpa_supplicant"), b.pid("udhcpc"))
    b.dit("depart : wpa_supplicant herite du stylet, comme sur la liseuse", w[0] != [] and b.sh("ls -l /proc/$(pp wpa_supplicant | tr -d ' ')/fd | grep -c s5p_tsp") == "1")
    p = subprocess.Popen(["ssh", *b.opt, "-p", str(b.port), "root@127.0.0.1", f"{S} demarrer"], stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    time.sleep(2.5); p.kill(); p.wait()
    b.dit("connexion coupee pendant demarrer : l'afficheur demarre quand meme", b.attendre(lambda: b.etat() == "AFFICHE page 0/0", 20), b.etat())
    b.lot("a", [A, B]); r = b.montrer("a"); b.dit("montrer apres reconnexion", r.fin == "AFFICHE OK 2", r.fin)
    b.sh("killall dropbear"); time.sleep(1); b.appui(11)
    b.dit("dropbear entierement arrete : l'affichage et les boutons continuent", b.montre(B) and len(b.pid("affiche_e60")) == 1)
    b.dit("Wi-Fi intact : memes wpa_supplicant et udhcpc", (b.pid("wpa_supplicant"), b.pid("udhcpc")) == w)
    b.dit("rien de /home n'est ouvert (fd, cwd, exe, maps)", b.sh("tenus") == "", b.sh("tenus")[:200])
    o, c = b.v.sh("umount /home"); b.dit("/home se demonte pendant l'affichage", c == 0 and b.sh("ls /home") == "", o)
    b.appui(19); b.dit("/home demonte : les boutons marchent", b.montre(A))
    b.appui(3, 0); ok = b.attendre(lambda: len(b.pid("MainApp")) == 1); b.dit("/home demonte, Retour : MainApp relance avec son environnement", ok and "QWS_MOUSE_PROTO=s5pc100_mouseplugin LANG=ko_KR.UTF-8" in b.lancements()[-1])
    b.fini(); time.sleep(3); b.sh("mount -t vfat /dev/ram0 /home")
    b.sh("rm -f /tmp/stylet; printf '\\241\\001\\1121\\001\\001\\001\\001\\241\\001\\1132\\001\\001\\001\\001' >/dev/ttySAC2; sleep 1")
    b.dit("vrai pilote : apres ce cycle avec Wi-Fi, MainApp recoit le stylet", b.sh("cat /tmp/stylet 2>/dev/null") != "")
    r = b.sh(f"{S} demarrer"); b.dit("nouveau demarrer sans rallumer le Wi-Fi : PRET, aucun blocage", r == "AFFICHE PRET", r); b.sh(f"{S} arret"); b.retour("second cycle, sans Wi-Fi", 3)
    b.wifi(); r = b.sh(f"{S} demarrer"); b.dit("nouveau demarrer apres Wi-Fi rallume dans MainApp : PRET", r == "AFFICHE PRET", r)
    b.sh(f"{S} arret"); b.retour("troisieme cycle, avec Wi-Fi", 4)

def g_absent(b):
    b.sh("kill $(pp MainApp); sleep 1")
    r = b.demarrer(); b.dit("MainApp absent, moins de 60 s apres l'allumage : refuse", "demarrage" in r.fin and r.returncode == 1, r.fin)
    b.sh("while read a b </proc/uptime; [ ${a%.*} -lt 61 ]; do sleep 1; done", 80)
    b.sh("rm -f /home/E60/mainapp.env"); r = b.demarrer(); b.dit("MainApp absent ensuite : PRET", r.fin == "AFFICHE PRET", r.fin)
    b.cmd("arret"); b.fini(); l = b.lancements()[-1]
    b.dit("sans environnement sauve : valeurs de rcS, rien de SSH", "QWS_MOUSE_PROTO=s5pc100_mouseplugin LANG=ko_KR.UTF-8" in l and l.endswith("ssh="), l)

def g_mac(b):
    """la vraie commande du Mac (zsh, avec les simulateurs macOS de tests/envoyer_mac) parle au vrai script"""
    o = f"{b.d}/outils"; os.makedirs(o); t = f"{b.d}/tmp"; os.makedirs(t); SIM = SIMULATEURS_MAC
    for x in ("osascript", "dessin.py", "md5", "sips", "sw_vers"): os.symlink(os.path.abspath(f"{SIM}/{x}"), f"{o}/{x}")
    cfg = f"{b.d}/config"; open(cfg, "w").write(f"Host e60\n HostName 127.0.0.1\n Port {b.port}\n User root\n IdentityFile {b.d}/cle\n IdentitiesOnly yes\n UserKnownHostsFile {b.d}/kh\n StrictHostKeyChecking accept-new\n")
    for x in ("ssh", "scp"): open(f"{o}/{x}", "w").write(f'#!/bin/sh\nexec /usr/bin/{x} -F {cfg} "$@"\n'); os.chmod(f"{o}/{x}", 0o755)
    cp = f"{b.d}/Envoyer_E60.command"; shutil.copy(COMMANDE_MAC, cp)
    node = os.path.dirname(os.path.realpath(shutil.which("node"))); py = os.path.dirname(sys.executable)
    env = {"PATH": "/usr/bin:/bin", "HOME": b.d, "TMPDIR": t, "LANG": "C.UTF-8", "E60_TEST_PATH": f"{o}:{node}:{py}"}
    def mac(*a):
        r = subprocess.run(["zsh", cp, *a], env=env, capture_output=True, text=True, timeout=150, stdin=subprocess.DEVNULL)
        r.t = " | ".join((r.stdout + r.stderr).strip().split("\n")[-2:]); return r
    f = f"{b.d}/essai.txt"; open(f, "w").write("Bonjour la liseuse\n" * 120)
    r = mac("--etat"); b.dit("Mac --etat, rien d'affiche", r.returncode == 0 and "Aucun document" in r.stdout, r.t)
    r = mac(f); m = re.search(r"Affiché sur la liseuse : (\d+) page", r.stdout); b.dit("Mac : envoi d'un texte, affiche", r.returncode == 0 and bool(m), r.t)
    n = m[1] if m else "?"; r = mac("--etat"); b.dit("Mac --etat", r.returncode == 0 and f"page 1 sur {n}" in r.stdout, r.t)
    b.dit("Mac : rien ne reste dans /tmp/affiche", b.sh("ls /tmp/affiche") == "", b.sh("ls /tmp/affiche"))
    r = mac("--arret"); b.dit("Mac --arret", r.returncode == 0 and "Affichage quitté" in r.stdout, r.t); b.retour("Mac --arret")
    b.sh("sleep 300 & echo $! >/tmp/lancer_koreader.pid"); r = mac(f); b.dit("Mac : refus de la liseuse rapporte", r.returncode == 1 and "KOReader, Notes" in r.stderr, r.t)
    b.dit("Mac : envoi refuse efface", b.sh("ls /tmp/affiche") == "")

def g_stylet(b):
    """liberer_stylet : Wi-Fi arrete juste avant la relance, etat douteux si ce n'est pas possible"""
    b.wifi(); b.lot("a", [A]); r = b.montrer("a"); b.dit("montrer", r.fin == "AFFICHE OK 1", r.fin)
    r = b.cmd("arret"); b.dit("arret par SSH : la reponse arrive avant la coupure du Wi-Fi", r.fin == "AFFICHE ARRETE" and r.returncode == 0, r.fin); b.retour("arret")
    j = b.sh(f"cat {T}/journal"); b.dit("journal : Wi-Fi arrete, puis stylet libre (code 0), puis MainApp", re.search(r"Wi-Fi coupe.*code 0 .*relance de MainApp", j, re.S) is not None)
    b.sh("rm -f /tmp/stylet; sleep 3; printf '\\241\\001\\1121\\001\\001\\001\\001\\241\\001\\1132\\001\\001\\001\\001' >/dev/ttySAC2; sleep 1")
    b.dit("vrai pilote : MainApp recoit le stylet apres le cycle", b.sh("cat /tmp/stylet 2>/dev/null") != "")
    b.wifi(); r = b.demarrer(); b.dit("nouveau cycle avec Wi-Fi : PRET", r.fin == "AFFICHE PRET", r.fin)
    b.sh("kill -STOP $(pp wpa_supplicant)"); b.sh(f"{S} arret"); b.retour("wpa_supplicant qui ne s'arrete pas", 3)
    b.dit("  stylet marque douteux", b.sh(f"readlink {T}/stylet_douteux") == "1")
    b.sh("kill -9 $(pp wpa_supplicant) 2>/dev/null; sleep 3"); r = b.sh(f"{S} demarrer")
    b.dit("  demarrer ensuite : refuse, MainApp intact", "douteux" in r and len(b.pid("MainApp")) == 1, r)

GROUPES = ["affichage", "refus", "refus2", "remplacement", "place", "plein", "precisions", "arrets", "secours", "bloque", "mainapp", "verrous", "deconnexion", "absent", "mac", "stylet"]
def lancer(arg):
    i, nom = arg; t = time.time()
    try: b = Banc(nom, 2400 + 10 * i)
    except Exception as e: return nom, [f"ECHEC demarrage de la machine virtuelle : {e!r}"[:600]], 1, 1, 0
    b.stricte = True
    try: globals()["g_" + nom](b); b.bilan(b.stricte)
    except Exception as e: b.dit(f"exception {e!r}"[:1500], False)
    try: open(f"{b.d}/journal.txt", "w").write(b.sh(f"cat {T}/journal"))
    except Exception: pass
    b.v.stop(); return nom, b.lignes, b.nb, b.ko, time.time() - t

if __name__ == "__main__":
    choix = sys.argv[2:] or list(GROUPES)
    if "mac" in choix and not (os.path.isfile(COMMANDE_MAC) and os.path.isdir(SIMULATEURS_MAC)):
        choix.remove("mac"); print("groupe mac saute : commande du Mac ou simulateurs absents")
    t0 = time.time(); total = ko = 0
    with cf.ProcessPoolExecutor(int(os.environ.get("PARALLELE", "4"))) as ex:
        for nom, l, n, k, d in ex.map(lancer, [(GROUPES.index(g), g) for g in choix]):
            print(f"\n== {nom} : {n - k}/{n} en {d:.0f} s"); print("\n".join(l), flush=True); total += n; ko += k
    print(f"\n=== TOTAL : {total - ko} reussis sur {total}, {len(choix)} groupes, {time.time() - t0:.0f} s")
    sys.exit(ko != 0)
