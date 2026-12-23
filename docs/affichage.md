# Affichage direct depuis le Mac (V1.5)

*English version: [en/affichage.md](en/affichage.md)*

Une commande envoie une image, un PDF ou un texte du Mac à la liseuse, qui l'affiche aussitôt en plein écran. On
tourne ensuite les pages avec les boutons. Le transfert passe par **SSH** ([ssh.md](ssh.md)), déjà en place : aucun
autre port n'est ouvert, et rien ne sort du réseau local.

<p>
<img src="photos/affichage_carnet.jpg" alt="Page d'un PDF fictif affichée sur la liseuse, photo de l'écran" width="300">
<img src="photos/affichage_carte.jpg" alt="Carte fictive affichée sur la liseuse, photo de l'écran" width="400">
</p>

*Photos de la liseuse, redressées et recadrées. Les documents sont inventés ([demo/](demo/)).*

- Le Mac fait tout le travail : il convertit chaque page en 600x800 pixels. La liseuse ne reçoit que des pages prêtes.
- Les pages restent en mémoire vive (`/tmp`), jamais dans `/home`. Elles disparaissent quand on quitte.
- Rien n'est lancé au démarrage : l'afficheur ne tourne que pendant l'affichage.

## Utilisation

Liseuse allumée, sur l'interface Samsung, **Wi-Fi allumé**, câble USB débranché, et SSH ouvert, donc **moins de 60 min
après le démarrage** ([plus bas](#ssh-se-ferme-60-min-après-le-démarrage)).

```sh
zsh tools/envoyer_mac/Envoyer_E60.command document.pdf
```

Ou, sans rien taper d'autre : `zsh`, une espace, puis glisser la commande et le fichier dans Terminal. Un nouvel envoi
remplace le document affiché, sans quitter.

| Fichiers | Affichage |
|---|---|
| png, jpg, heic, gif (première image), tiff | une page, image entière centrée |
| pdf | toutes les pages, 60 au plus |
| txt, md | texte tel quel |

| Option | Effet |
|---|---|
| `--pages 3-10` | seulement ces pages (ou `--pages 5`) ; pdf et texte |
| `--remplir` | remplit l'écran en rognant ce qui dépasse ; images et pdf |
| `--marges` | retire les marges blanches, même cadre sur toutes les pages ; pdf |
| `--page-entiere` | PDF d'imprimeur : montre aussi le fond perdu et les traits de coupe ; sinon, seul le format fini |
| `--tourner 90` | tourne de 90, 180 ou 270 degrés, dans le sens des aiguilles d'une montre |
| `--trame oui\|non` | tramage partout ou nulle part ; sinon automatique : photos tramées, teintes unies (cartes, tableaux) en fin quadrillage régulier, textes et traits jamais |
| `--contraste simple\|fort` | noircit les textes gris pâles et fins ; ne touche ni au blanc, ni aux fonds unis, ni aux photos, ni au texte clair sur fond sombre |
| `--taille 24` | taille du texte en points d'écran, de 12 à 60 ; texte |
| `--apercu DOSSIER` | écrit en PNG ce que l'écran montrerait, avec ses vrais gris (le noir y est gris foncé), sans rien envoyer |
| `--etat` | page affichée en ce moment |
| `--arret` | quitte l'affichage et revient à l'interface Samsung ; le Wi-Fi de la liseuse se coupe |
| `--diagnostic` | vérifie sur ce Mac chaque brique de la conversion, sans la liseuse |
| `--mesure` | avec un fichier : détail du temps de conversion |
| `--aide` | aide complète |

L'hôte SSH est `e60` (celui de `~/.ssh/config`, voir [ssh.md](ssh.md#6-nom-court-dans-sshconfig)) ; pour un autre :
`E60_HOTE=nom` devant la commande. Rien n'est envoyé ailleurs qu'à la liseuse ; les fichiers temporaires du Mac sont
effacés à la fin.

Pour essayer sans document personnel : [carte_fictive.png](demo/carte_fictive.png),
[paysage_fictif.jpg](demo/paysage_fictif.jpg) et [carnet_fictif.pdf](demo/carnet_fictif.pdf), quatre pages avec traits
de coupe et mire de lisibilité. Tout y est calculé par [creer_demo.py](demo/creer_demo.py).

### Boutons

| Bouton | Effet |
|---|---|
| Page suivante (Next), Bas, Droite | page suivante |
| Page précédente (Prev), Haut, Gauche | page précédente |
| Entrée | redessine la page (retire les traces) |
| Retour ou Accueil | quitte, retour à l'interface Samsung |

Le stylet, le volume, Menu et marche/arrêt sont sans effet. Des appuis rapides ne s'empilent pas : l'écran va
directement à la page finale.

### Après avoir quitté

**Le Wi-Fi est coupé, et SSH avec lui.** Pour envoyer un autre document, rallumer d'abord le Wi-Fi dans l'interface
Samsung. L'explication est [plus bas](#pourquoi-quitter-coupe-le-wi-fi-et-ssh).

## Installation

Prérequis : SSH installé ([ssh.md](ssh.md#installation)) et `E60/tsp2ev` présent. Ce dernier l'est déjà avec KOReader ;
il sert ici à vérifier que le stylet est libre, pas à le lire.

Deux fichiers à copier, sans toucher au reste :

| Fichier (dépôt) | Sur la liseuse | md5 attendu |
|---|---|---|
| `src/affiche_e60/affiche_e60` (compilé) | `E60/affiche_e60` | `fe4af97aa2c85b05dfd863ad42ae2727` |
| `koreader-port/E60/lancer_affiche.sh` | `E60/lancer_affiche.sh` | `51828479e64597810437f41329e97f27` |

```sh
sh src/affiche_e60/build.sh
scp -O src/affiche_e60/affiche_e60 koreader-port/E60/lancer_affiche.sh e60:/home/E60/
ssh e60 'cd /home/E60 && md5sum affiche_e60 lancer_affiche.sh && ls -l tsp2ev'
```

Comparer les empreintes, câble USB débranché pendant la copie. Aucun redémarrage n'est nécessaire.

Premier essai, batterie accessible et aucun document ouvert dans l'interface Samsung :

```sh
ssh e60 'sh /home/E60/lancer_affiche.sh demarrer'
```

La réponse attendue est `AFFICHE PRET`, avec un écran blanc et le texte « Affichage direct : en attente d'une page ».
Le bouton Retour ramène l'interface Samsung.

**Désinstaller** : supprimer `E60/affiche_e60`, `E60/lancer_affiche.sh` et `E60/affiche.log`. Laisser
`E60/mainapp.env`, partagé avec KOReader et Notes.

## Ce qu'il faut savoir

### Pourquoi quitter coupe le Wi-Fi et SSH

Ce n'est pas un défaut, mais une protection du stylet.

1. L'interface Samsung (MainApp) ouvre le stylet au démarrage. Les deux programmes du Wi-Fi qu'elle lance,
   `wpa_supplicant` et `udhcpc`, en **héritent** et le gardent ouvert, même quand MainApp est arrêté.
2. Pendant l'affichage, le Wi-Fi reste allumé : ces deux programmes tiennent donc toujours l'ancien accès au stylet.
3. Si MainApp était relancé ainsi, il couperait lui-même le Wi-Fi peu après. La fermeture de l'ancien accès
   arrêterait alors la lecture du stylet dans le noyau : **stylet mort**.
4. Ensuite, arrêter MainApp (pour KOReader, Notes ou un autre affichage) pourrait le bloquer pour de bon en **état D** :
   impossible à tuer, batterie à retirer.

Ces effets ont été reproduits en machine virtuelle avec le vrai pilote du stylet
([resultats_stylet.txt](../tests/affiche/resultats_stylet.txt), cas A et B). `lancer_affiche.sh` arrête donc `udhcpc` et
`wpa_supplicant` **juste avant** de relancer MainApp, comme KOReader et Notes, puis vérifie que le stylet est libre
(cas C). Sur la liseuse, le stylet remarche après chaque retour. Détails du pilote : [stylet.md](stylet.md).

### Un écran blanc avant la première page

L'encre électronique garde des traces de l'image précédente : sur les premiers essais, les icônes de l'interface
Samsung restaient visibles derrière le document. Un passage par un écran entièrement blanc les a fait disparaître.
L'afficheur en montre donc un avant la première page, ou l'écran d'attente, blanc lui aussi. En tournant les pages,
de légères traces peuvent revenir : **Entrée** les retire.

### SSH se ferme 60 min après le démarrage

C'est le réglage normal de SSH ([ssh.md](ssh.md#durée-de-60-min)). Passé ce délai :

- le document affiché reste, les boutons aussi ; quitter avec **Retour** ;
- plus aucun envoi n'est possible : redémarrer la liseuse, ou allonger la durée (`E60/ssh/DUREE`).

### Gris et lisibilité

L'écran accepte 16 niveaux mais n'en montre que 8, dont environ 6 bien distincts ([ecran.md](ecran.md#gris--16-niveaux-acceptés-8-montrés)).
La commande du Mac (version 3) en tient compte. Les photos sont tramées. Une teinte unie est rendue par un fin
quadrillage de deux gris, ce qui donne des teintes intermédiaires. Textes et traits prennent le gris le plus proche.

Constaté sur la liseuse avec les documents fictifs :

- mire : les 16 cases sont dans le bon ordre, chacune plus claire que la précédente
  ([mesures](ecran.md#avec-la-commande-du-mac-version-3)) ;
- carte : 20 à 40, 40 à 80 et plus de 80 se distinguent ; « moins de 5 » et « 5 à 10 » restent proches ;
- le quadrillage se voit de près ;
- le dégradé continu de la mire montre de fines stries verticales, de cause non établie ;
- un texte de corps 6 ou 7 points reste difficile à lire ;
- un texte gris clair (165 et 195 sur 255) reste très pâle : essayer `--contraste` ;
- une image en largeur gagne à être tournée (`--tourner 90`).

## Sécurité

Mêmes règles que KOReader et Notes ([securite.md](securite.md)) :

- **Jamais deux programmes sur l'écran.** `lancer_affiche.sh` n'arrête MainApp qu'en état A stable, et ne dessine qu'une
  fois MainApp parti. `affiche_e60` le revérifie avant chaque dessin et toutes les 0,5 s ; en cas de doute, il s'arrête.
- **Verrou commun** : KOReader, Notes, le menu de démarrage et l'affichage s'excluent.
- **MainApp est toujours relancé**, même si l'afficheur ou son lanceur est tué. Seule exception : un afficheur bloqué
  dans le pilote de l'écran. `arret` répond alors `AFFICHE REFUS : afficheur bloque...` ; sans déblocage, retirer la
  batterie.
- **Stylet douteux** : s'il ne se libère pas en quittant, `demarrer` refuse ensuite. Redémarrer la liseuse **avant**
  d'ouvrir KOReader ou Notes, qui ne connaissent pas ce cas.
- Un lot n'est affiché qu'après contrôle des noms, des tailles et des md5, hors de portée de l'ordinateur. Les liens
  symboliques sont refusés. Un lot refusé laisse l'affichage en cours intact.
- Un seul type de rafraîchissement est utilisé : complet et synchrone (`eFULL`), le premier vérifié sur la liseuse.
- Aucun fichier de `/home` ne reste ouvert pendant l'affichage.

Qui a la clé SSH peut afficher ce qu'il veut, mais il a déjà un accès root ([ssh.md](ssh.md#limites)).

## Protocole

Pour écrire un client sur un autre système. Texte d'origine :
[PROTOCOLE.md](../src/affiche_e60/PROTOCOLE.md) (v1.1).

**Une page** : fichier brut de **240 000 octets**, sans en-tête. 600x800 pixels, 4 bits par pixel, 300 octets par ligne,
de haut en bas. Pixel d'abscisse paire dans le quartet **haut** ; 0 = noir, 15 = blanc.

**Un lot** : un dossier `/tmp/affiche/envoi.ID/` qui contient `p0001.raw`, `p0002.raw`… sans trou, 60 pages au plus, et
`lot.md5` : une ligne `md5  pNNNN.raw` par page (deux espaces, sortie de `md5sum`). `ID` : 1 à 32 caractères parmi
`A-Z a-z 0-9 _ -`.

```sh
ssh e60 'sh /home/E60/lancer_affiche.sh place'
ssh e60 'mkdir -p /tmp/affiche/envoi.essai1'
scp -O p*.raw lot.md5 e60:/tmp/affiche/envoi.essai1/
ssh e60 'sh /home/E60/lancer_affiche.sh montrer essai1'
```

| Commande | Effet | Dernière ligne écrite | Code |
|---|---|---|---|
| `demarrer` | arrête MainApp dans les règles, lance l'afficheur, rend la main | `AFFICHE PRET` ou `AFFICHE REFUS : raison` | 0 / 1 |
| `place` | nombre de pages acceptables, de 0 à 60 | un nombre | 0 |
| `montrer ID` | contrôle le lot et l'affiche, page 1 ; démarre l'afficheur s'il le faut | `AFFICHE OK n` ou `AFFICHE REFUS : raison` | 0 / 1 |
| `arret` | quitte l'afficheur, relance MainApp | `AFFICHE ARRETE`, ou `AFFICHE REFUS : raison` si l'arrêt échoue | 0 / 1 |
| `etat` | page affichée (`0/0` : afficheur lancé, sans document) | `AFFICHE page i/n` ou `AFFICHE ARRETE` | 0 |

- `demarrer` et `montrer` détachent l'afficheur : il survit à la fin de la session SSH.
- `place` garde 8 Mo libres dans `/tmp` et compte le lot affiché, car l'ancien et le nouveau coexistent un moment.
- `montrer` efface les envois abandonnés depuis plus de 10 min, et tout lot refusé.
- Journal : `/tmp/affiche_e60/journal`, copié dans `E60/affiche.log` en quittant.

Dans les commentaires des scripts, `PROTOCOLE.md` est le fichier ci-dessus et `LISEZMOI.md` est remplacé par ce document.

## Limites

- Images fixes seulement : un rafraîchissement complet prend environ 1 s. Ce n'est pas un second écran.
- 60 pages par envoi, moins si `/tmp` est occupé. Pas de zoom ni de recherche sur la liseuse.
- Quitter coupe le Wi-Fi ; SSH se ferme après 60 min.
- Pas de mise en veille pendant l'affichage, Wi-Fi allumé : la batterie se vide plus vite (non mesuré).
- Ne pas brancher le câble USB pendant l'affichage : cas non essayé sur la liseuse.
- La commande fournie ne fonctionne que sur Mac ; ailleurs, suivre le protocole.

## État des essais

### Sur la liseuse (23 décembre 2026)

| Essai | Résultat |
|---|---|
| Installation des deux fichiers, md5 ; `place` | ✅ 60 pages |
| `demarrer` : écran d'attente | ✅ net |
| Image : sens, centrage, gris | ✅ |
| Image tournée de 90 degrés, tramage coupé : petits textes lisibles | ✅ |
| PDF de plusieurs pages ; boutons | ✅ (détail touche par touche non noté) |
| Nouveau document envoyé sans quitter | ✅ |
| PDF avec traits de coupe : seul le format fini est affiché | ✅ |
| Durée d'un envoi de PDF, conversion comprise | environ 1 min, mesurée une seule fois |
| Écran blanc avant la première page | ✅ traces disparues |
| Entrée : retire les traces | ✅ |
| Retour : interface Samsung, stylet actif, Wi-Fi coupé | ✅ à chaque cycle |
| SSH après avoir rallumé le Wi-Fi | ✅ |
| Carte et carnet fictifs envoyés par la version 3 de la commande | ✅ affichés ; limites [plus haut](#gris-et-lisibilité) |

### Sur un vrai Mac (23 décembre 2026, macOS 27.2.1, version 3)

| Essai | Résultat |
|---|---|
| `--diagnostic` | ✅ 30 sur 30 |
| Conversion d'un PDF de 12 pages, un processus | 0,98 s par page |
| La même, quatre processus | 0,28 s par page |

La commande choisit seule le nombre de processus : la moitié des cœurs, quatre au plus. Durées relevées sur un seul Mac, sans l'envoi.

### En machine virtuelle seulement

`tests/affiche/` démarre un noyau 2.6.29.4 dans `qemu-system-arm` avec le BusyBox et la glibc de la liseuse, le
serveur SSH du projet et le **vrai pilote du stylet**. L'écran, les boutons et MainApp y sont **factices**.
**198 essais réussis sur 198** ([resultats_essais.txt](../tests/affiche/resultats_essais.txt)). N'ont été vus que là :

- refus des lots abîmés, incomplets, trop longs ou piégés (liens symboliques, noms inattendus) ;
- `/tmp` plein ; connexion coupée pendant l'envoi ou `montrer` ;
- commande `arret` ; exclusion avec KOReader, Notes et le menu ;
- afficheur ou lanceur tué, afficheur bloqué, MainApp qui résiste ou revient tout seul ;
- `/home` démonté pendant l'affichage ; stylet marqué douteux ; retour sans environnement sauvé.

### Commande du Mac, sans Mac

`tests/envoyer_mac/` fait tourner la commande complète avec de faux outils macOS, et compare ses calculs à une seconde
écriture en Python. **112 essais réussis sur 112**
([resultats_tests.txt](../tests/envoyer_mac/resultats_tests.txt)).

L'écran y est simulé à partir des 8 gris mesurés. Trois comparaisons sont gardées, version 2 à gauche, version 3 à
droite ; à regarder à 100 %, car réduire l'image déforme le quadrillage :
[carte](../tests/envoyer_mac/comparaison/carte_p1.png),
[carnet, page 2](../tests/envoyer_mac/comparaison/carnet_p2.png),
[carnet, page 4](../tests/envoyer_mac/comparaison/carnet_p4.png).

### Pas vérifié

- Tenue pendant des heures : Wi-Fi sans MainApp, consommation.
- Fin des 60 min de SSH pendant un affichage.
- Conversion sur un second Mac.

## Construction et essais sur PC

```sh
sh src/affiche_e60/build.sh
# attendu : fe4af97aa2c85b05dfd863ad42ae2727  affiche_e60
```

C sans libc, même chaîne que `notes_e60` (`arm-linux-gnueabi-gcc` 13.3.0), et même police (`police.h`, DejaVu).

Pour refaire les essais, il faut, en plus des prérequis de [ssh.md](ssh.md#en-émulation), les sources GPL du noyau Samsung
([noyau.md](noyau.md)), pour le pilote du stylet, et une installation de musl. Rien de cela n'est fourni.

```sh
sh src/tsp2ev/build.sh
sh src/ssh/build.sh
arm-linux-gnueabi-gcc -static -Os -o tests/ssh/ajout_hasard tests/ssh/ajout_hasard.c
export NOYAU_SRC=... NOYAU_OBJ=... RACINE=... TSP=... MUSL=...    # voir en tête de construire_banc.sh
sh tests/affiche/construire_banc.sh /tmp/banc
python3 tests/affiche/essais.py /tmp/banc
python3 tests/affiche/etude_stylet.py /tmp/banc
```

Environ 4 min, quatre machines virtuelles à la fois (`PARALLELE=2` pour en réduire le nombre). Le groupe `mac` fait
parler la vraie commande du Mac, avec de faux outils macOS, au vrai script ; il est sauté si `tools/envoyer_mac` ou
`tests/envoyer_mac` manque.

La commande du Mac est un seul fichier, assemblé à partir de `tools/envoyer_mac/src/`. Ses essais n'utilisent ni Mac ni
liseuse, et durent environ 2 min :

```sh
sh tools/envoyer_mac/construire.sh
# attendu (md5) : 10a3627eea9cdd09170b25e743b34300  Envoyer_E60.command
python3 tests/envoyer_mac/test_tout.py
```

Il faut `zsh`, `node`, `poppler-utils` et, pour Python, Pillow, numpy, reportlab et pypdf, plus les polices Liberation.

Refaire les documents fictifs (Pillow, numpy, reportlab, polices DejaVu) : `python3 docs/demo/creer_demo.py DOSSIER`.
