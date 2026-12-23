# Menu de démarrage « KOReader, Samsung ou Notes » (V1, troisième choix en V1.3)

*English version: [en/menu.md](en/menu.md)*

À chaque démarrage complet, après l'écran d'accueil Samsung, la liseuse affiche un menu :

- bouton **Page suivante** (Next) → **KOReader** ;
- bouton **Page précédente** (Prev) → **interface Samsung** ;
- bouton **Entrée** (centre du pavé, clavier ouvert) → **Notes** ([notes.md](notes.md)) ;
- **aucune touche pendant 10 s** → interface Samsung (choix par défaut).

Notes n'est proposé que si `E60/notes_e60` et `E60/lancer_notes.sh` sont présents et non vides.
Sinon le menu garde ses deux choix d'origine, avec exactement le même écran.

Le menu n'apparaît qu'après une **extinction complète** (appui long). Un appui court ne fait
qu'une mise en veille : `rcS` ne s'exécute pas au réveil, donc pas de menu.

Plus besoin de telnet ni d'ordinateur pour lancer KOReader. En quittant KOReader
(menu → Exit) ou Notes (Quitter ou bouton Retour), l'interface Samsung revient.

<p><img src="photos/menu_trois_choix.jpg" alt="Menu à trois choix, photo de l'écran" width="300"></p>

*Photo de l'écran de la vraie liseuse, recadrée et redressée : le menu de la V1.3.*

<p>
<img src="photos/menu_demarrage_clavier.jpg" alt="Menu de démarrage à deux choix sur la liseuse" width="300">
<img src="photos/lancement_koreader.jpg" alt="Lancement de KOReader" width="300">
<img src="photos/retour_samsung.jpg" alt="Retour à l'interface Samsung" width="300">
</p>

*Photos de la vraie liseuse : le menu à deux choix (V1), l'écran affiché après Next, l'écran affiché avant
le retour à l'interface Samsung.*

Aperçus générés en simulation (image exacte écrite dans le framebuffer, convertie par
`tests/menu/fb2png.py`) :

<p>
<img src="images/apercu_menu_notes.png" alt="Aperçu du menu à trois choix (simulation)" width="300">
<img src="images/apercu_menu.png" alt="Aperçu du menu à deux choix, sans Notes (simulation)" width="300">
<img src="images/apercu_message.png" alt="Aperçu du message (simulation)" width="300">
</p>

## Fichiers

| Fichier (dépôt) | Sur la liseuse | Rôle |
|---|---|---|
| `koreader-port/E60/menu_demarrage.sh` | `/home/E60/menu_demarrage.sh` | script du menu (attente, arrêt de MainApp, choix, relance) |
| `src/menu_e60/` → `menu_e60` | `/home/E60/menu_e60` | programme C sans libc qui dessine le menu et lit les touches |
| `koreader-port/E60/lancer_koreader.sh` | `/home/E60/lancer_koreader.sh` | lanceur de KOReader (nouvelle version, accepte MainApp déjà arrêté) |
| `koreader-port/E60/lancer_notes.sh`, `notes_e60`, `tsp2ev_notes` | `/home/E60/` | Notes, facultatif ([notes.md](notes.md)) |
| `scripts/Custom/customrun_menu_test.sh` | `/home/Custom/customrun.sh` | **phase 1** : essai unique (telnet + menu, une seule fois) |
| `scripts/phase2/permarun.sh` | `/home/Custom/permarun.sh` | **phase 2** : menu à chaque démarrage |
| `scripts/ssh/permarun.sh` | `/home/Custom/permarun.sh` | V1.4 : menu **et SSH** à chaque démarrage, remplace le précédent ([ssh.md](ssh.md)) |
| `tests/menu/` | — | simulation sur PC (`simulation.sh`, `fb2png.py`, résultats) |

`tsp2ev` (V0) est aussi nécessaire : `menu_demarrage.sh` s'en sert pour vérifier l'état
du stylet (`tsp2ev --verifier`), et KOReader pour le stylet.

## Fonctionnement

`rcS` (script de démarrage du firmware) exécute `customrun.sh` ou `permarun.sh` **au
premier plan, avant MainApp**. Ces scripts ne font que lancer `menu_demarrage.sh`
**détaché** (`setsid nohup ... &`) et rendent la main immédiatement : le démarrage
n'est jamais retardé ni bloqué.

`menu_demarrage.sh` déroule ensuite :

0. `E60/MENU_OFF` existe → sortie immédiate, rien n'est touché. Verrou
   (`/tmp/menu_demarrage.lock`) contre un double lancement.
1. **Attente de l'état A** : MainApp lancé, tenant le stylet avec `ktouchparserd` actif
   (`tsp2ev --verifier` = 1), vérifié toutes les 2 s, **90 s au plus**, puis confirmé
   3 s plus tard (même pid, même état). Sinon : on ne touche à rien, l'interface
   Samsung reste. Raison : arrêter MainApp entre l'ouverture du stylet et le démarrage de
   son parseur bloquerait le processus en état D (voir [stylet.md](stylet.md)).
2. Sauvegarde de l'environnement de MainApp (`/proc/PID/environ` → `E60/mainapp.env`),
   puis arrêt de MainApp (SIGTERM, SIGKILL après 5 s). Si MainApp ne s'arrête pas :
   **abandon sans rien dessiner**.
3. `menu_e60 menu 10 notes` (sans `notes` si Notes n'est pas installé) dessine le menu (rafraîchissement complet eFULL) puis lit
   `/dev/input/event0`, ouvert seulement **après** l'affichage (les touches appuyées
   avant sont ignorées) :
   code 11 (Next) → sortie 10, code 19 (Prev) → 20, code 10 (Entrée, seulement avec `notes`) → 40,
   délai écoulé → 30.
   Chaque appel de `menu_e60` est surveillé : s'il ne rend pas la main à temps, il est
   tué et on revient à Samsung.
4. Next : message « Lancement de KOReader / Veuillez patienter… », puis
   `lancer_koreader.sh` (qui coupe le Wi-Fi, lance `tsp2ev` et KOReader, et relance
   MainApp à la sortie). Entrée : même principe avec `lancer_notes.sh`. Prev ou délai : message « Interface Samsung / Chargement… »,
   puis relance de MainApp avec son environnement d'origine.

Quoi qu'il arrive après l'arrêt de MainApp (erreur, code inattendu, signal reçu),
un `trap` relance MainApp ; un `menu_e60` encore présent est d'abord arrêté. Seule exception : si
`notes_e60` est impossible à arrêter, MainApp n'est **pas** relancé, car deux programmes d'affichage
figeraient la liseuse. Il faut alors retirer la batterie.

### Règles de sécurité appliquées

- **Ne jamais dessiner pendant que MainApp tourne** (affichage concurrent = liseuse
  figée, constaté en V0, voir [securite.md](securite.md)) : `menu_e60` n'est lancé
  qu'après avoir constaté l'arrêt de MainApp.
- **Attendre l'état A** avant d'arrêter MainApp (pas de processus bloqué en état D).
- **Samsung par défaut** : 10 s sans touche, état A jamais atteint, fichier manquant,
  écran ou touches inutilisables → interface Samsung.
- **Rien ne bloque `rcS`** : tout est détaché.
- Codes de sortie de `menu_e60` : 1 usage, 2 écran (`/dev/fb0`) inutilisable,
  3 touches illisibles. Code 2 : retour direct à Samsung ; autres erreurs : écran
  effacé puis Samsung.

## Installation

Prérequis : la V0 installée et fonctionnelle (KOReader, `tsp2ev`, `lancer_koreader.sh`),
voir [koreader.md](koreader.md).

1. Compiler `menu_e60` : `sh src/menu_e60/build.sh` (empreinte attendue ci-dessous).
2. Liseuse branchée en USB, copier dans `E60/` : `menu_e60`, `menu_demarrage.sh`, et la
   nouvelle version de `lancer_koreader.sh` (depuis `koreader-port/E60/`).
3. Vérifier les empreintes sur le disque USB (`MD5SUMS`).

### Phase 1 : essai unique (recommandé d'abord)

Copier `scripts/Custom/customrun_menu_test.sh` sous le nom **`Custom/customrun.sh`**
(md5 `16ddb43fe4f8014adf4ec0b68b427d04`). Ce lanceur démarre la console telnet **et** le
menu. Le firmware l'exécute **une seule fois** puis le renomme `customrun-DATE.sh` :
si quelque chose se passe mal, le démarrage suivant est normal (ni menu, ni telnet).
Pour refaire l'essai, recopier le fichier.

### Phase 2 : menu permanent (après validation de la phase 1)

Copier `scripts/phase2/permarun.sh` sous le nom **`Custom/permarun.sh`**
(md5 `092e8397b546e42a89d72afec0cb427d`). `rcS` l'exécute à **chaque** démarrage. La
ligne telnet y est commentée (console sans mot de passe : à décommenter seulement sur un
réseau domestique de confiance).

État : la phase 2 est **installée et validée** sur la liseuse de test (22 décembre 2026).

### Menu et SSH (V1.4, facultatif)

`scripts/ssh/permarun.sh` (md5 `da896485dd8f4e28f2e022b320857262`) remplace le fichier de la phase 2. Il
lance le menu de la même façon, puis SSH, sans telnet. Il s'installe par `scripts/ssh/installer.sh`, une
fois SSH validé ([ssh.md](ssh.md#8-rendre-ssh-permanent-et-retirer-telnet)). C'est lui qui figure dans
`MD5SUMS` : avec le fichier de la phase 2, `md5sum -c` signale `Custom/permarun.sh` comme différent,
ce qui est normal.

État : installé sur la liseuse, SSH présent et telnet absent après redémarrage. L'affichage du menu avec
ce fichier n'a pas été noté explicitement ; en émulation, il lance bien le script du menu (factice).
`MENU_OFF` n'arrête pas SSH (pour SSH : `E60/SSH_OFF`).

### Passer à la version à trois choix (V1.3)

Remplacer `E60/menu_e60` et `E60/menu_demarrage.sh`, puis ajouter les fichiers de Notes
([notes.md](notes.md#installation)). `permarun.sh` ne change pas. En simulation, un mélange de
l'ancien et du nouveau fonctionne aussi, avec deux choix seulement.

## Désactiver / désinstaller

- **Désactiver sans rien supprimer** : créer le fichier vide `E60/MENU_OFF` sur le disque
  USB (le supprimer pour réactiver). Le menu sort alors immédiatement sans rien toucher.
- **Désinstaller la phase 2** : supprimer `Custom/permarun.sh` (SSH ne démarre alors plus non plus).
- Facultatif : supprimer `E60/menu_e60`, `E60/menu_demarrage.sh`, `E60/menu.log`,
  `E60/mainapp.env`. L'ancien lancement depuis telnet reste possible.

## Journaux

- `E60/menu.log` : déroulement du menu (attente de l'état A, arrêt de MainApp, code de
  `menu_e60`, relance). Limité à environ 100 Ko.
- `E60/koreader.log` : lanceur de KOReader (comme en V0).
- `Custom/0_customrun_lance.txt` : date du dernier passage du lanceur de la phase 1.

## Résultats mesurés sur la liseuse

| Essai | Résultat |
|---|---|
| Phase 1 (`customrun.sh` unique : telnet + menu) | ✅ menu affiché après l'accueil Samsung, net et lisible |
| Délai d'attente de l'état A | état A atteint **8 s** après le lancement du script |
| Apparition du menu | environ **+12 s** (état A + 3 s de confirmation + arrêt de MainApp) |
| Next → KOReader, **sans telnet** | ✅ stylet actif, sortie code 0, `tsp2ev` arrêté en 1 s, état B, MainApp relancé |
| Aucune touche pendant 10 s → Samsung | ✅ code 30, MainApp relancé |
| Prev → Samsung | ✅ code 20, MainApp relancé |
| Phase 2 (`permarun.sh`, permanent), après extinction complète | ✅ menu affiché, Next → KOReader, sortie code 0 |

Les trois chemins (Next, Prev, délai) sont donc validés sur la liseuse avec le menu à deux choix.

Avec le menu à trois choix (V1.3, 22 et 23 décembre 2026) :

| Essai | Résultat |
|---|---|
| Affichage du menu à trois choix | ✅ |
| Entrée → Notes, puis retour à Samsung | ✅ |
| Next → KOReader | ✅ |
| Prev → Samsung | ✅ annoncé par l'utilisateur le 23 décembre 2026 |
| Affichage du menu avec le `permarun.sh` de SSH, sans telnet | ✅ annoncé par l'utilisateur le 23 décembre 2026, après un redémarrage complet |

### Simulation sur PC

`tests/menu/simulation.sh` rejoue le démarrage avec des bouchons (faux `rcS`, faux MainApp,
faux `tsp2ev`, faux `luajit`, touches injectées par une FIFO, écran = fichier) ; le vrai
binaire ARM `menu_e60` tourne sous `qemu-arm`. 38 cas. Les 14 d'origine : Next, Prev, délai, état A jamais
atteint, écran en échec, touches en échec, `menu_e60` bloqué, fichiers absents, `MENU_OFF`,
MainApp qui résiste à SIGTERM, double lancement, lanceur refusé, signal pendant le menu,
non-régression du lancement depuis telnet. Les 24 nouveaux, avec les vrais `lancer_notes.sh` et
`notes_e60` : choix Notes, plantage, lanceur absent ou tué, stylet refusé ou occupé, signaux,
`notes_e60` impossible à arrêter, `/home` libre après Notes, mélange avec les fichiers de la V1.2.2.
Résultat : **38 cas réussis, 0 en échec**
([resultats_simulation.txt](../tests/menu/resultats_simulation.txt)).

```sh
sh src/menu_e60/build.sh                       # construit src/menu_e60/menu_e60
sh src/notes_e60/build.sh                      # construit src/notes_e60/notes_e60
SIM_ISOLE=1 unshare --pid --fork --mount-proc sh -c 'busybox ash tests/menu/simulation.sh; exit $?'
```

Quelques cas seulement : `... simulation.sh next prev`. `unshare` (root) isole les processus ; sans
lui, `notes_coince` est sauté. Pour lancer plusieurs groupes de cas en parallèle, donner à chacun
son `unshare` et son `SIM_DIR`. Les cas `compat_*` et `notes_lanceur_absent` extraient l'ancien menu
de l'historique git : il faut un clone complet et le compilateur croisé.

Prérequis : `busybox`, `qemu-arm` (paquet `qemu-user`), Python 3 + Pillow pour
`fb2png.py`. Ne pas lancer sur une machine où tourne un processus nommé `MainApp`
(sans `unshare`, la simulation tue ceux qu'elle trouve).

## Problèmes ouverts, non expliqués

Vus une seule fois chacun, à surveiller :

- **Démarrage bloqué sur la barre de progression Samsung pleine.** `customrun.sh` n'a pas été
  exécuté pendant ce démarrage. Un appui long, puis un redémarrage normal, ont suffi. Cause
  inconnue.
- **Disque USB absent.** Pendant un démarrage avec le menu et telnet, le disque de la liseuse
  n'est pas apparu sur l'ordinateur. Il est revenu après désactivation du menu (`E60/MENU_OFF`)
  et un redémarrage complet. Cause très probable, reproduite et corrigée depuis : `telnet.sh`
  (v3), lancé depuis `/home`, empêchait de le démonter ([telnet.md](telnet.md)). Un
  disque absent peut aussi avoir d'autres causes : voir [usb.md](usb.md).

## Construction de `menu_e60` et police

```sh
sh src/menu_e60/build.sh
# attendu : 49dd61a87809f3b659d696346703ac93  menu_e60
```

Même chaîne que `epdtest`/`tsp2ev` (`arm-linux-gnueabi-gcc` 13.3.0, sans libc). Empreinte
retrouvée à l'identique lors de la préparation de ce dépôt. `menu_demarrage.sh` :
`59232d63f2b230817633e8cbe24c53e3`. Version à deux choix (V1 à V1.2.2) : `menu_e60`
`301ea0e7574f68233efe89b8cf06f251`, `menu_demarrage.sh` `592b543165e6d0f340d13e304e926bac`.

La police est intégrée sous forme de glyphes bitmap 4 bits dans `font_data.h`, **fourni**
dans le dépôt pour que la construction soit reproductible. Pour le régénérer (outil hôte,
Python 3 + Pillow, police DejaVu Sans Bold) :

```sh
cd src/menu_e60
python3 -I genfont.py /usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf > font_data.h
```

(Si `font_data.h` est absent, `build.sh` le régénère ainsi.) Avec DejaVu 2.37 et
Pillow 13.0.0 / FreeType 2.14.3, le fichier obtenu est identique à celui du dépôt ;
une autre version peut donner un rendu (et donc une empreinte) légèrement différent.
Licence de la police : [src/menu_e60/FONT_LICENSE.txt](../src/menu_e60/FONT_LICENSE.txt).
