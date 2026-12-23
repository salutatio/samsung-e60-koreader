# KOReader sur Samsung E60 (SNE-60K, 2010) — V1.5

*English version: [README.md](README.md)*

Portage **non officiel** de [KOReader](https://github.com/koreader/koreader) sur la liseuse
Samsung E60 (modèle SNE-60K, 2010), **sans soudure, sans ouvrir l'appareil et sans flasher
de firmware** : tout passe par la mémoire interne accessible en USB et par un script
lancé au démarrage.

> **Condition indispensable** : ce projet ne flashe rien, mais le firmware doit **déjà** être le 1002.0 avec la
> modification communautaire « bohwaz », qui exécute les scripts de `/home/Custom`
> ([docs/telnet.md](docs/telnet.md)). Sans elle, rien ne se lance. Elle vient du firmware communautaire **FoxFirmware v2.1** (2011), qui n'est pas fourni
> ici : l'installer demande de flasher, avec un risque ([docs/telnet.md](docs/telnet.md#doù-vient-cette-modification)).
>
> **Essayé sur une seule liseuse**, à vos risques. Projet réalisé avec l'aide d'une IA, pour le code et la documentation.
>
> **Pour installer sans compiler** : [télécharger le paquet V1.5](https://github.com/salutatio/samsung-e60-koreader/raw/telechargement/e60-koreader-v1.5.zip) (zip, 0,6 Mo ; [empreintes et sources](https://github.com/salutatio/samsung-e60-koreader/tree/telechargement)).

> **Version V1.5** : **affichage direct** depuis le Mac. Une commande envoie une image, un PDF ou un texte à la
> liseuse par SSH, et les boutons tournent les pages ([docs/affichage.md](docs/affichage.md)). Facultatif. Les autres
> programmes sont ceux de la V1.4.
>
> **Version V1.4.1** : documentation en anglais.
>
> **Version V1.4** : un accès **SSH par clé** remplace la console telnet sans mot de passe
> ([docs/ssh.md](docs/ssh.md)). Facultatif : KOReader et Notes n'en ont pas besoin.
>
> Au démarrage, un menu propose **KOReader** (bouton Page suivante),
> l'**interface Samsung** (bouton Page précédente, ou automatiquement après 10 s) ou
> **Notes** (bouton Entrée) : écriture et dessin au stylet, pages enregistrées sur la liseuse,
> puis converties en texte, Word et PDF sur Mac, sans connexion ([docs/notes.md](docs/notes.md)).
> Plus besoin de telnet. En quittant KOReader ou Notes, l'on revient à l'interface Samsung.
>
> **Expérimental** : un **second noyau** a été démarré depuis la mémoire vive, sans rien
> flasher ([docs/noyau.md](docs/noyau.md)). Réussi 2 fois sur 2 à ce jour ; inutile pour KOReader.

<p align="center">
<img src="docs/photos/menu_trois_choix.jpg" alt="Menu de démarrage à trois choix, photo de l'écran" width="320">
<img src="docs/photos/lancement_koreader.jpg" alt="Lancement de KOReader depuis le menu" width="320">
</p>

## Objectif

Donner une seconde vie à une liseuse de 2010 (Linux 2.6.29.4, 256 Mo de RAM, écran e-ink
600x800 à 8 niveaux de gris, stylet Hanwang) en y faisant tourner un lecteur moderne,
tout en gardant intact le logiciel Samsung d'origine (« MainApp »).

## État (V1.5)

| Fonction | État |
|---|---|
| **Menu de démarrage « KOReader, Samsung ou Notes »**, sans telnet ([docs/menu.md](docs/menu.md)) | ✅ permanent ; KOReader, Notes et Prev validés avec ce menu, délai validé avec le précédent |
| **Notes** : écriture, tailles, gomme à l'écran, annuler, pages ([docs/notes.md](docs/notes.md)) | ✅ ; bout gomme du stylet et écriture très rapide compris |
| Conversion des notes en txt, docx et pdf sur Mac, hors ligne ([docs/notes.md](docs/notes.md#conversion-sur-mac)) | ✅ sur un Mac ; texte à relire (7,7 % d'erreurs sur une seule page de 78 caractères) |
| **Affichage direct** d'images, de PDF et de textes depuis le Mac, par SSH ([docs/affichage.md](docs/affichage.md)) | ✅ sur la liseuse ; cas d'erreur vus en machine virtuelle seulement |
| Écran (pilote `s3c_epd`, rafraîchissements complets et partiels) | ✅ ; 8 gris montrés sur 16 acceptés ([docs/ecran.md](docs/ecran.md#gris--16-niveaux-acceptés-8-montrés)) |
| Boutons (pavé directionnel, OK, Retour, Menu, Accueil, pages, volume) | ✅ |
| Stylet dans KOReader (toucher, glisser, appui long) via `tsp2ev` | ✅ |
| Quitter KOReader → retour à l'interface Samsung | ✅ |
| Date et heure système (horloge RTC corrigée) | ✅ |
| **SSH** par clé, sans mot de passe : commandes, console, `scp -O` ([docs/ssh.md](docs/ssh.md)) | ✅ ; port fermé automatiquement (vérifié avec une durée de 5 min) |
| Telnet retiré du démarrage, avec retour possible par USB ([docs/ssh.md](docs/ssh.md#si-ssh-ne-répond-plus--deux-secours-par-usb)) | ✅ |
| Démarrage d'un second noyau, **expérimental** ([docs/noyau.md](docs/noyau.md)) | 🧪 2 démarrages réussis sur 2 avec `e60boot` v0.5 |

**Limites connues de la V1.5**

- Le menu apparaît une dizaine de secondes **après** l'écran d'accueil Samsung (il attend
  que l'interface Samsung soit dans un état sûr avant de l'arrêter), soit environ 12 s.
- Le menu n'apparaît qu'après une **extinction complète** (appui long), pas au réveil d'une
  simple mise en veille (appui court).
- Le **Wi-Fi est coupé** pendant KOReader et Notes (nécessaire pour libérer le stylet, voir
  [docs/stylet.md](docs/stylet.md)) ; il faut le réactiver dans l'interface Samsung ensuite.
- Pas de mise en veille (le bouton marche/arrêt est neutralisé dans KOReader), pas
  d'indication de batterie.
- La gomme du stylet n'est pas utilisée dans KOReader.
- Notes : l'écran suit l'écriture avec un léger retard, et la reconnaissance sur Mac varie d'une
  lecture à l'autre ([docs/notes.md](docs/notes.md#qualité-de-la-reconnaissance)).
- SSH : accès root complet dès que la clé est acceptée ; pas de SFTP (`scp -O` obligatoire) ;
  injoignable quand le Wi-Fi est coupé, y compris par les réglages automatiques de l'interface Samsung.
- Affichage direct : quitter coupe le Wi-Fi et SSH, à rallumer avant l'envoi suivant ; images fixes, 60 pages au plus ;
  commande pour Mac seulement ([docs/affichage.md](docs/affichage.md#limites)).
- USB : le disque n'apparaît pas à chaque branchement ([docs/usb.md](docs/usb.md)).

**Problèmes ouverts, non expliqués** (vus une fois chacun, détails dans
[docs/menu.md](docs/menu.md#problèmes-ouverts-non-expliqués) et
[docs/usb.md](docs/usb.md#ce-qui-reste-incertain))

- Un démarrage est resté bloqué sur la barre de progression Samsung pleine ; un appui long a
  suffi pour redémarrer normalement. Cause inconnue.
- La liseuse partageait son disque USB, mais le Mac ne le voyait pas. Revenu après un redémarrage
  complet.

## Contenu du dépôt

```
README.fr.md         ce document (référence)
README.md            version anglaise de ce document
LICENSE              AGPL-3.0 (texte complet)
MD5SUMS              empreintes des fichiers installés sur la liseuse (chemins relatifs à /home)
docs/en/             notices en anglais (journal : résumé seulement)
docs/                documentation détaillée (français, référence ; matériel, écran, boutons, stylet, KOReader,
                     menu de démarrage, Notes, SSH, affichage direct, telnet, USB, date, noyau, journal des tests,
                     sécurité)
docs/demo/           documents fictifs pour essayer l'affichage direct, et le programme qui les crée
docs/images/         aperçus simulés (menu, Notes)
docs/photos/         photos de la liseuse (menu, KOReader, retour Samsung, second noyau, affichage direct)
src/epdtest/         outil de test de l'écran (C sans libc) + build.sh
src/tsp2ev/          pont stylet -> événements input (C sans libc) + build.sh
src/notes_e60/       programme Notes (C sans libc, police DejaVu intégrée)
src/tsp2ev_notes/    variante de tsp2ev pour Notes (bout gomme du stylet)
src/menu_e60/        programme du menu de démarrage (C sans libc, police DejaVu intégrée)
src/affiche_e60/     afficheur des pages envoyées par le Mac (C sans libc), et protocole
src/ssh/             serveur SSH : correctif, options et construction de dropbear (sources à
                     télécharger, voir docs/ssh.md)
src/noyau/           EXPÉRIMENTAL : modules noyau e60_k3 et e60boot, tests sur PC (GPL-2.0)
koreader-port/       fichiers à copier dans /home de la liseuse (mêmes chemins) :
  E60/               lanceurs de KOReader, de Notes et de l'affichage direct, script du menu, ssh.sh,
                     scripts de test
  koreader/          fichiers ajoutés/modifiés dans KOReader
  patches/           le correctif de frontend/device.lua sous forme de diff
scripts/Custom/      scripts exécutés au démarrage (mod « bohwaz » du firmware) :
                     telnet (customrun.sh), essai unique du menu (customrun_menu_test.sh),
                     telnet et SSH (customrun_ssh.sh)
scripts/phase2/      permarun.sh : menu à chaque démarrage (installation permanente)
scripts/ssh/         permarun.sh : menu et SSH à chaque démarrage, sans telnet ;
                     arreter_telnet.sh, et installer.sh à lancer sur le Mac
tools/traits2png.py  rend une page de Notes en PNG haute définition (Python 3)
tools/convertir_notes_mac/  convertisseur pour Mac : txt, docx, pdf
tools/envoyer_mac/   commande pour Mac : envoie un document à la liseuse
tests/menu/          simulation du démarrage avec menu sur PC (qemu-arm + BusyBox)
tests/notes/         essais de Notes et de son lanceur sur PC
tests/notes_mac/     essais du convertisseur sans Mac (faux outils macOS)
tests/ssh/           essais de SSH et de son installateur sous un noyau 2.6.29.4 émulé
tests/affiche/       essais de l'affichage direct sous le même noyau, avec le vrai pilote du stylet
tests/envoyer_mac/   essais de la commande du Mac (faux outils macOS)
```

Aucun binaire n'est dans le dépôt (un paquet compilé est dans la branche [`telechargement`](https://github.com/salutatio/samsung-e60-koreader/tree/telechargement)) : `epdtest`, `tsp2ev`, `menu_e60`, `notes_e60`, `tsp2ev_notes`,
`affiche_e60` et `dropbear` se reconstruisent avec leur `build.sh` (empreintes attendues dans
[docs/koreader.md](docs/koreader.md#empreintes-des-binaires), [docs/menu.md](docs/menu.md),
[docs/notes.md](docs/notes.md#installation), [docs/affichage.md](docs/affichage.md#installation) et
[docs/ssh.md](docs/ssh.md#construire-dropbear)).
Les modules de `src/noyau/` ne sont pas fournis compilés non plus.
Ni le paquet KOReader, ni les binaires ou firmwares Samsung ne sont inclus.

## Prérequis

- Une Samsung E60 dont le firmware exécute `/home/Custom/customrun.sh` au démarrage
  (firmware 1002.0 avec la modification « bohwaz », voir [docs/telnet.md](docs/telnet.md)).
- Un ordinateur avec un compilateur croisé `arm-linux-gnueabi-gcc` (pour `tsp2ev`,
  `menu_e60`, `notes_e60`, `tsp2ev_notes`, `affiche_e60` et `dropbear`).
- Le paquet officiel **KOReader `kindle-legacy`** (testé : v2026.07.1), téléchargé depuis
  la page *Releases* de KOReader.
- Pour la console (SSH ou telnet, facultative depuis la V1) : un réseau Wi-Fi domestique de
  confiance. Telnet n'a **pas de mot de passe** ; il ne sert plus qu'à installer SSH et en secours.

## Installation (résumé)

Détails : [docs/koreader.md](docs/koreader.md).

1. Brancher la liseuse en USB, Wi-Fi coupé : la mémoire interne (`/home` sur la liseuse) apparaît
   comme un disque. Sinon, voir [docs/usb.md](docs/usb.md).
2. Décompresser le paquet KOReader `kindle-legacy` et copier son dossier `koreader/`
   à la racine du disque (→ `/home/koreader`).
3. Copier par-dessus le contenu de `koreader-port/` (→ `/home/E60/...` et
   `/home/koreader/...`), plus `tsp2ev` compilé dans `E60/`.
4. Vérifier les empreintes **sur le disque USB** avant d'éjecter :
   `md5sum -c MD5SUMS` (depuis la racine du disque, après y avoir copié `MD5SUMS`). Les
   fichiers facultatifs non installés (Notes, menu, SSH, affichage direct, telnet) sont signalés comme absents.
   `Custom/permarun.sh` y est celui de la V1.4 (menu et SSH) ; celui du menu seul est signalé
   comme différent, son empreinte est dans [docs/menu.md](docs/menu.md).
   Sur macOS : `md5 -r` puis comparaison.
5. Menu de démarrage (V1) : copier aussi `menu_e60` (compilé) et `menu_demarrage.sh` dans
   `E60/`, puis `scripts/Custom/customrun_menu_test.sh` sous le nom `Custom/customrun.sh`
   (essai unique), et enfin, une fois l'essai validé, `scripts/phase2/permarun.sh` sous
   le nom `Custom/permarun.sh` (permanent). Détails : [docs/menu.md](docs/menu.md).
6. Notes (V1.3, facultatif) : copier dans `E60/` `notes_e60` et `tsp2ev_notes` (compilés) et
   `lancer_notes.sh`. Le menu propose alors le troisième choix. Détails :
   [docs/notes.md](docs/notes.md#installation).
7. SSH (V1.4, facultatif) : construire `dropbear`, créer une clé, l'autoriser depuis telnet,
   puis retirer telnet du démarrage. Détails : [docs/ssh.md](docs/ssh.md#installation).
8. Affichage direct (V1.5, facultatif, demande SSH) : compiler `affiche_e60`, puis le copier avec
   `lancer_affiche.sh` dans `E60/`, par `scp -O`. Détails : [docs/affichage.md](docs/affichage.md#installation).
9. Pour la console telnet seule (sans menu) : copier `scripts/Custom/customrun.sh` et
   `telnet.sh` dans `Custom/`.
10. Éjecter proprement, redémarrer la liseuse.

## Lancement

**Avec le menu de démarrage (V1)** : allumer la liseuse après une extinction complète
(appui long) ; après l'écran d'accueil Samsung, le menu apparaît. **Page suivante** (Next) =
KOReader, **Page précédente** (Prev) = interface Samsung, **Entrée** = Notes (si installé), rien
pendant 10 s = interface Samsung. Pour ne plus afficher le menu :
créer le fichier vide `E60/MENU_OFF` sur le disque USB. Journal : `/home/E60/menu.log`.

**Depuis une console** (`ssh e60`, ou `telnet <IP_DE_LA_LISEUSE>`) :

```sh
setsid nohup sh /home/E60/lancer_koreader.sh </dev/null >/dev/null 2>&1 &
```

La session est coupée (le Wi-Fi est arrêté pour libérer le stylet). KOReader
apparaît après quelques secondes. Pour en sortir : menu de KOReader → **Exit** (Quitter) ;
l'interface Samsung revient d'elle-même. Journal : `/home/E60/koreader.log`.

Variante boutons seuls (Wi-Fi et console conservés) :

```sh
KO_E60_STYLET=0 setsid nohup sh /home/E60/lancer_koreader.sh </dev/null >/dev/null 2>&1 &
```

**Depuis le Mac (V1.5)**, SSH ouvert et Wi-Fi allumé :

```sh
zsh tools/envoyer_mac/Envoyer_E60.command document.pdf
```

Page suivante et Page précédente tournent les pages, Entrée redessine, Retour quitte. Le Wi-Fi est alors coupé : le
rallumer avant l'envoi suivant.

## Photos

| Menu de démarrage (V1) | Après « Page suivante » | Après « Page précédente » ou 10 s |
|---|---|---|
| <img src="docs/photos/menu_demarrage.jpg" alt="Menu de démarrage" width="240"> | <img src="docs/photos/lancement_koreader.jpg" alt="Lancement de KOReader" width="240"> | <img src="docs/photos/retour_samsung.jpg" alt="Retour à l'interface Samsung" width="240"> |

| Affichage direct (V1.5) : page d'un PDF | Carte | Mire, avant | Mire, après (version 3) |
|---|---|---|---|
| <img src="docs/photos/affichage_carnet.jpg" alt="Page d'un PDF fictif" width="200"> | <img src="docs/photos/affichage_carte.jpg" alt="Carte fictive" width="200"> | <img src="docs/photos/affichage_mire.jpg" alt="Mire de lecture" width="200"> | <img src="docs/photos/affichage_mire_v3.jpg" alt="Mire de lecture, version 3" width="200"> |

Les documents affichés sont fictifs ([docs/demo/](docs/demo/)). L'écran n'a que 8 gris ; la version 3 de la commande du
Mac compose les teintes intermédiaires ([docs/ecran.md](docs/ecran.md#avec-la-commande-du-mac-version-3)).

## Feuille de route

- ~~**V1** : menu au démarrage « KOReader ou Samsung »~~ : fait (Samsung par défaut après 10 s).
- ~~**V1.1** : installation permanente du menu (phase 2), test du bouton Prev~~ : fait.
- Comprendre le démarrage resté bloqué une fois.
- Niveau de batterie dans KOReader.
- Mise en veille / réveil.
- Wi-Fi pendant KOReader (aujourd'hui coupé pour libérer le stylet).
- Plus tard : gomme du stylet dans KOReader.
- ~~**V1.2** : premier démarrage d'un second noyau depuis la mémoire vive~~ : fait,
  expérimental ([docs/noyau.md](docs/noyau.md)).
- Second noyau : essayer un noyau modifié.
- ~~**V1.3** : « Notes », écriture au stylet et conversion sur Mac~~ : fait.
- Notes : mesurer le retard visible.
- ~~**V1.4** : SSH par clé à la place de telnet~~ : fait.
- SSH : mesurer l'effet de la veille sur la durée d'ouverture du port.
- ~~**V1.5** : affichage direct depuis le Mac~~ : fait.
- Affichage direct : l'essayer pendant plusieurs heures.
- Notes, envisagé : reconnaissance ligne par ligne, en comparant plusieurs lectures.

## Sécurité

Lire [docs/securite.md](docs/securite.md) **avant** toute manipulation. En particulier :
ne jamais dessiner à l'écran pendant que l'interface Samsung tourne (le menu de démarrage
attend l'arrêt complet de MainApp avant d'afficher quoi que ce soit), ne jamais
`kill -9` sur `tsp2ev`, ne jamais toucher aux partitions système (dont
`/dev/mmcblk0p7`, le noyau de secours) ni aux fichiers de mise à jour du firmware, ne jamais
appeler les ioctls qui écrivent l'onde de l'écran en mémoire flash ([docs/ecran.md](docs/ecran.md#gris--16-niveaux-acceptés-8-montrés)). Le saut vers
un second noyau (`e60boot`) reste expérimental : il peut figer la liseuse et obliger à retirer la
batterie ([docs/noyau.md](docs/noyau.md)).

Telnet ouvre à tout le réseau local un accès root à la liseuse, sans mot de passe : préférer SSH
([docs/ssh.md](docs/ssh.md)). Ne jamais exposer la liseuse à Internet, ni copier une clé privée
dessus.

## Crédits

- [KOReader](https://github.com/koreader/koreader) et ses contributeurs : tout le lecteur,
  le paquet `kindle-legacy` (glibc ≤ 2.5) qui tourne tel quel sur l'E60.
- Le projet communautaire *e60-open* et la modification « bohwaz » du firmware, qui ont
  documenté la liseuse et ouvert la porte aux scripts personnels.
- [Dropbear](https://matt.ucc.asn.au/dropbear/dropbear.html) (Matt Johnston et contributeurs) et
  [musl](https://musl.libc.org/), pour le serveur SSH.
- Samsung, pour les sources GPL du noyau (pilotes `s3c_epd`, `s5pc100_tsp` et `mod_usb`), lues pour
  comprendre les ioctls et le branchement USB.

## Licence

AGPL-3.0-or-later (voir [LICENSE](LICENSE)). Les glyphes de police intégrés à `menu_e60`
(`src/menu_e60/font_data.h`), à `notes_e60` (`src/notes_e60/police.h`) et à `affiche_e60`
(`src/affiche_e60/police.h`) sont dérivés de DejaVu Sans Bold (licence Bitstream Vera /
DejaVu, voir [src/menu_e60/FONT_LICENSE.txt](src/menu_e60/FONT_LICENSE.txt)). Les fichiers dérivés de KOReader
(`koreader-port/koreader/...`, le correctif de `frontend/device.lua`) sont sous AGPL-3.0
comme KOReader. Voir [koreader-port/README.md](koreader-port/README.md).

Exception : le contenu de `src/noyau/` (modules noyau, tests et correctif du noyau vanilla) est
une œuvre séparée, sous **GPL-2.0** seulement comme le noyau Linux ; voir
[src/noyau/LICENSE.GPL-2.0](src/noyau/LICENSE.GPL-2.0). Le correctif du noyau d'essai
`tests/ssh/noyau_essai_reseau.patch` et le module d'essai `tests/affiche/noyau/` (`Kbuild`, `faux_e60.c`,
`init_module.c`) sont aussi sous GPL-2.0 : ce module inclut le pilote du stylet de Samsung, `s5pc100_tsp.c`, non fourni ici,
qui se déclare `GPL v2`.

Dropbear et musl, compilés par `src/ssh/build.sh`, gardent leurs licences permissives (MIT pour
l'essentiel) : [src/ssh/LICENSE.dropbear](src/ssh/LICENSE.dropbear) et
[src/ssh/LICENSE.musl](src/ssh/LICENSE.musl). `src/ssh/e60.patch` suit la licence de Dropbear.

## Avertissement

Projet personnel, **sans garantie**. Vous l'utilisez **à vos risques et périls** : une
erreur de manipulation peut figer la liseuse (retrait de la batterie nécessaire) ou, en
cas de non-respect des règles de sécurité, l'endommager. Ce projet n'est affilié ni à
Samsung, ni au projet KOReader.
