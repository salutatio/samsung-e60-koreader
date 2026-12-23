#!/usr/bin/env python3
"""Version 2 à gauche, version 3 à droite, avec les gris réels de l'écran (simulateur ecran.py ; à regarder à 100 %).
python3 comparer.py COMMANDE_V2 SIMULATEURS_V2 DOSSIER_DE_SORTIE   (la version 2 n'est pas dans le dépôt ;
comparaison/ garde trois des images produites ; les .png de DOSSIER_DE_SORTIE sont effacés)"""
import glob, os, shutil, subprocess, sys, tempfile
ICI = os.path.dirname(os.path.abspath(__file__)); sys.path.insert(0, ICI); sys.dont_write_bytecode = True
import documents as D, ecran as E, numpy as np
from PIL import Image
DEPOT = os.path.dirname(os.path.dirname(ICI)); MAC = DEPOT + "/tools/envoyer_mac"; DEMO = DEPOT + "/docs/demo/"; SORTIE = sys.argv[3]
T = tempfile.mkdtemp(prefix="comparer_"); chemin = ":".join(os.path.dirname(shutil.which(x)) for x in ("node", "python3", "pdftoppm"))
def lot(cmd, sim, f, o):
    d = tempfile.mkdtemp(dir=T); subprocess.run(["zsh", cmd, f, "--apercu", d + "/a", *o], env={**os.environ, "E60_TEST_PATH": sim + ":" + chemin, "TMPDIR": T}, check=True, capture_output=True); return sorted(glob.glob(d + "/a/*.png"))
D.gris_pales(T + "/pales.pdf")
CAS = [("carnet", DEMO + "carnet_fictif.pdf", []), ("carnet_contraste_fort", DEMO + "carnet_fictif.pdf", ["--contraste", "fort"]), ("carte", DEMO + "carte_fictive.png", ["--tourner", "90"]), ("paysage", DEMO + "paysage_fictif.jpg", ["--tourner", "90"]),
       ("gris_pales", T + "/pales.pdf", []), ("gris_pales_simple", T + "/pales.pdf", ["--contraste", "simple"]), ("gris_pales_fort", T + "/pales.pdf", ["--contraste", "fort"])]
def niveaux(f): im = Image.open(f); return np.asarray(im) if im.mode == "P" else np.asarray(im.convert("L")) // 17   # aperçu v3 : numéros de niveau ; v2 : gris théoriques
try:
    os.makedirs(SORTIE, exist_ok=True)
    for x in glob.glob(SORTIE + "/*.png"): os.remove(x)
    for nom, f, o in CAS:
        a, b = lot(sys.argv[1], sys.argv[2], f, o), lot(MAC + "/Envoyer_E60.command", ICI + "/simulateurs", f, o); assert len(a) == len(b)
        for i, z in enumerate(zip(a, b)):
            im = Image.new("L", (1210, 800), 0)
            for j, n in enumerate(z): im.paste(Image.fromarray((255 * E.CODE + .5).astype(np.uint8)[niveaux(n) >> 1]), (610 * j, 0))
            im.save("%s/%s_p%d.png" % (SORTIE, nom, i + 1), optimize=True)
finally: shutil.rmtree(T)
