# Notes : écriture au stylet (V1.3)

*English version: [en/notes.md](en/notes.md)*

« Notes » transforme la liseuse en carnet : on écrit et on dessine au stylet, les pages sont
enregistrées toutes seules, et un script pour Mac les convertit en texte, Word et PDF **sans
connexion**. On l'ouvre depuis le menu de démarrage ([menu.md](menu.md)).

<p><img src="images/apercu_notes.png" alt="Aperçu simulé de Notes : la page et la confirmation d'effacement" width="620"></p>

*Aperçu **simulé** sur PC (image écrite par le programme, écriture générée par le script de test),
pas une photo de la liseuse. À gauche la page, à droite la confirmation avant effacement.*

## Utilisation

Démarrage complet de la liseuse, puis au menu : bouton **Entrée** (centre du pavé, clavier ouvert).
Notes s'ouvre sur la dernière page.

La barre du haut se touche au stylet :

| Case | Effet |
|---|---|
| Fin, Moyen, Épais, Large | taille du trait (1, 3, 5 ou 9 px, modulée par la pression) |
| Gomme | gomme de 24 px ; un second appui passe à la grande gomme (48 px) |
| Annuler | retire le dernier trait ou coup de gomme ; récupère aussi une page tout juste effacée |
| Préc., Suiv. | change de page |
| Page (n/total) | redessine tout l'écran (retire les traces) |
| Nouv. | ajoute une page à la fin |
| Effacer | vide la page, après confirmation |
| Quitter | enregistre et revient à l'interface Samsung |

Boutons : **Prev / Next** = page précédente / suivante, **Menu** = redessiner, **Retour** = quitter.
Le bout gomme du stylet efface aussi (confirmé sur l'appareil, voir
[Résultats](#résultats-sur-la-liseuse-22-et-23-décembre-2026)).

Enregistrement automatique après 2 s sans modification, toutes les 10 s environ si l'on écrit sans
s'arrêter, au changement de page et en quittant.

Le **Wi-Fi est coupé** pendant Notes, comme pendant KOReader ([stylet.md](stylet.md)) : le
réactiver ensuite dans l'interface Samsung.

## Installation

Prérequis : KOReader et le menu de démarrage installés ([koreader.md](koreader.md),
[menu.md](menu.md)). Les binaires ne sont pas fournis : les compiler.

```sh
sh src/notes_e60/build.sh
sh src/tsp2ev_notes/build.sh
sh src/menu_e60/build.sh
```

Copier ces cinq fichiers dans `E60/`, liseuse branchée en USB :

| Fichier (dépôt) | Sur la liseuse | md5 attendu |
|---|---|---|
| `src/notes_e60/notes_e60` (compilé) | `E60/notes_e60` | `3dfe09d0086a3dc295aeb7110a609c48` |
| `src/tsp2ev_notes/tsp2ev_notes` (compilé) | `E60/tsp2ev_notes` | `adffa0c999b34b6fabb00f63e3451ca1` |
| `koreader-port/E60/lancer_notes.sh` | `E60/lancer_notes.sh` | `aeb17b55dd635a549a9db1c381ad48d0` |
| `src/menu_e60/menu_e60` (compilé) | `E60/menu_e60` | `49dd61a87809f3b659d696346703ac93` |
| `koreader-port/E60/menu_demarrage.sh` | `E60/menu_demarrage.sh` | `59232d63f2b230817633e8cbe24c53e3` |

Vérifier les empreintes sur le disque USB ([MD5SUMS](../MD5SUMS)), éjecter, puis faire un
redémarrage complet (appui long). `E60/tsp2ev` reste nécessaire au menu et à KOReader.

## Fichiers de pages

Dossier `Notes_E60/` du disque USB (`/home/Notes_E60` sur la liseuse), créé au premier lancement :

- `page-NNNN.traits` : l'original, en texte. Chaque trait garde sa taille, ses points, la pression
  et le temps. Il peut être rendu à toute échelle.
- `page-NNNN.png` : image de la page, 600x744 pixels, 16 niveaux de gris dans le fichier.
- `page-NNNN.traits.abime` : copie gardée si un fichier incomplet a été trouvé à l'ouverture.

```
E60-TRAITS 1
PAGE 600 744 DPI 167 CREE <s> MODIFIE <s>
T <gomme 0/1> <taille px> <nombre de points>
<x> <y> <pression 0-1023> <ms depuis le début du trait>
FIN <nombre de traits>
```

Chaque fichier est écrit à côté (`.tmp`), synchronisé, puis renommé : l'ancienne version reste
intacte jusque-là. S'il manque de la place, Notes l'affiche et garde la page en mémoire.

Pour une image nette sur ordinateur (Python 3 seul, sans dépendance) :

```sh
python3 tools/traits2png.py page-0001.traits     # -> page-0001@4x.png, 2400x2976
```

## Affichage

En mode **rapide** (défaut), chaque morceau de trait part vers l'écran sans attendre la fin du
précédent (`ePART_FASTEST` asynchrone, noir et blanc purs). Une passe de rattrapage suit après 0,4 s
de repos. Changement de page et case Page : rafraîchissement complet (`eFULL`).

| Mesuré sur la liseuse (min / moy / max) | Mode doux | Mode rapide (défaut) |
|---|---|---|
| Durée de l'appel d'affichage (ioctl) | 276 / 293 / 300 ms (n = 152) | 0 / 1 / 23 ms (n = 94) |
| Dernier point reçu → fin de l'appel | 276 / 346 / 586 ms | 0 / 7 / 45 ms |

`eFULL` : 948 ms.

**À lire avec prudence** : en mode rapide, l'appel rend la main avant que l'écran ait fini de
noircir. Ces chiffres ne sont donc **pas** le retard visible. Le temps de noircissement physique
n'est pas mesuré. Retard ressenti par l'utilisateur : environ 0,5 s en mode doux, « plus court » en
mode rapide. Détails : [ecran.md](ecran.md).

## Réglages

Notes se règle par la variable `NOTES_OPTIONS`, lue par `lancer_notes.sh`. Depuis telnet :

```sh
NOTES_OPTIONS="--strategie doux" setsid nohup sh /home/E60/lancer_notes.sh </dev/null >/dev/null 2>&1 &
```

| Option | Défaut | Rôle |
|---|---|---|
| `--strategie` | `rapide` | `rapide`, `direct` (attend l'écran), `doux` (mode rapide de KOReader), `gris` |
| `--intervalle MS` | 30 | temps minimal entre deux rafraîchissements (10 à 1000) |
| `--rattrapage MS` | 400 | repos avant la passe de rattrapage (0 = aucune) |
| `--repos MS` | 2000 | repos avant l'enregistrement automatique |

`NOTES_GOMME=0` utilise le `tsp2ev` d'origine, sans le bout gomme. Le menu lance toujours Notes avec
les réglages par défaut. Journal : `E60/notes.log`.

## Conversion sur Mac

`tools/convertir_notes_mac/Convertir_Notes_E60.command` copie les pages de la liseuse (qu'il ne fait
que lire), reconnaît l'écriture avec Vision, le moteur de macOS, et produit pour chaque page un
`.txt`, un `.docx` et un `.pdf` cherchable, plus un document regroupé. Rien à installer, rien n'est
envoyé par le script.

1. Brancher la liseuse en USB, en mode stockage.
2. Dans Terminal, taper `zsh` et une espace, glisser le fichier dans la fenêtre, puis Entrée. Le
   double-clic peut être refusé par macOS, car le fichier n'est pas signé.
3. Accepter l'accès au dossier Documents et au volume amovible.

Résultats dans `~/Documents/Notes_E60/Resultats/`. Si « Bureau et Documents » est synchronisé avec
iCloud, macOS y enverra lui-même ce dossier : utiliser `--dossier ~/Notes_E60` pour l'éviter.

| Option | Effet |
|---|---|
| `--diagnostic` | teste un par un les appels macOS utilisés |
| `--comparer N` | lit la page N avec 14 réglages (A à N) ; `--attendu "TEXTE"` calcule les taux d'erreur |
| `--reglage LETTRE` | convertit avec l'un d'eux (défaut : D, rendu haute définition des traits) |
| `--anglais` | français et anglais |
| `--marquer` | surligne dans le Word les passages peu sûrs |
| `--refaire` | reconvertit tout ; sinon une page inchangée est laissée telle quelle |
| `--source`, `--dossier`, `--aide` | dossier des pages, dossier de travail, aide complète |

Une page convertie puis corrigée à la main n'est pas écrasée : si elle change sur la liseuse, la
version corrigée passe dans `Anciennes_versions/`.

Le `.command` est assemblé à partir de `src/` par `construire.sh`
(md5 `c1ebdd8769908e18e32641c9a3919544`).

### Qualité de la reconnaissance

Une seule mesure, sur **une page de 78 caractères** d'une seule écriture :

| Image donnée à Vision | Erreurs par caractère |
|---|---|
| rendu haute définition des traits (réglage D, défaut) | 7,7 % |
| PNG de la liseuse agrandi | 14,1 % |

- C'est le résultat d'**une lecture d'une page**, pas une performance garantie.
- **La lecture dépend du contexte.** Après l'ajout d'un mot en bas d'une page, les cinq premières
  lignes, identiques au pixel près, ont été lues autrement, dont une nettement moins bien.
- **La confiance annoncée ne suffit pas** : une ligne fausse a été donnée à 1.00. Relire le texte ;
  l'image de la page reste dans le Word et le PDF.
- Piste envisagée, non faite : lire ligne par ligne et comparer plusieurs lectures.

## Résultats sur la liseuse (22 et 23 décembre 2026)

| Essai | Résultat |
|---|---|
| Écriture, tailles de trait, gomme à l'écran, Annuler | ✅ |
| Nouv., Prev et Next : trois pages créées | ✅ |
| Enregistrement, retour à l'interface Samsung | ✅ |
| Menu à trois choix, KOReader après installation | ✅ |
| Disque USB de la liseuse (« NO NAME ») présent après Notes | ✅ |
| Mac (macOS 27.2), diagnostic | ✅ 20 sur 20 |
| Mac, conversion : txt, docx et pdf produits et contrôlés | ✅ |
| Mac, second lancement sans changement : aucune reconversion | ✅ |
| Mac, second essai, trois pages | ✅ aucun échec |
| Bout gomme du stylet | ✅ annoncé par l'utilisateur le 23 décembre 2026 |
| Écriture très rapide : traits continus, sans trous | ✅ annoncé par l'utilisateur le 23 décembre 2026 |

## Limites

- Pas de texte tapé, de lignes de fond, de zoom, ni de déplacement de traits.
- Au plus 150 000 points ou 10 000 traits par page ; Notes prévient quand la page est pleine.
- Un arrêt brutal (batterie retirée) perd les dernières secondes d'écriture.
- Notes ne s'ouvre que par le menu, donc après un démarrage complet, ou depuis telnet.
- Convertisseur essayé sur un seul Mac et une seule écriture ; limites de lecture ci-dessus.

## Sécurité

Mêmes règles que KOReader ([securite.md](securite.md)) : `lancer_notes.sh` arrête MainApp avant tout
dessin, attend que le stylet soit libre, arrête `tsp2ev_notes` par SIGTERM (**jamais** `kill -9`),
puis relance MainApp. Seule exception : si `notes_e60` reste bloqué dans le pilote de l'écran,
MainApp n'est pas relancé, car deux programmes d'affichage figeraient la liseuse. Il faut alors
retirer la batterie.

## Retour en arrière

- **Retirer Notes** : supprimer `E60/lancer_notes.sh` (ou `E60/notes_e60`). Le menu revient tout
  seul à deux choix. Les pages de `Notes_E60/` ne sont pas touchées.
- **Revenir au menu de la V1.2.2** : reprendre `koreader-port/E60/menu_demarrage.sh`
  (md5 `592b543165e6d0f340d13e304e926bac`) et `src/menu_e60/` (binaire attendu
  `301ea0e7574f68233efe89b8cf06f251`) au commit `0476f98`.

## Tests sur PC

```sh
python3 tests/notes/test_notes.py                    # notes_e60 sous qemu-arm (root pour disque_plein)
busybox ash tests/notes/simulation_lanceur.sh        # lancer_notes.sh, 12 cas
python3 tests/notes_mac/test_tout.py                 # convertisseur, avec de faux outils macOS
```

Les suites lancent ou cherchent des processus nommés `MainApp` : pour les exécuter en même temps,
isoler chacune (`unshare --pid --fork --mount-proc sh -c '...; exit $?'`) et lui donner son propre
`SIM_DIR`. Prérequis : `qemu-arm`, `busybox`, le compilateur croisé, Pillow ; pour le convertisseur,
`node`, `zsh`, `poppler-utils`, `python-docx`, `pypdf` (LibreOffice facultatif).

Résultats : [Notes et lanceur](../tests/notes/resultats_tests.txt) (14 et 12 cas, aucun échec),
[convertisseur](../tests/notes_mac/resultats_tests.txt) (35 essais). Ces derniers vérifient
l'enchaînement, pas la reconnaissance : seuls les essais sur Mac la concernent.
