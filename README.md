# KOReader sur Samsung E60 (SNE-60K, 2010) — V1.2

Portage **non officiel** de [KOReader](https://github.com/koreader/koreader) sur la liseuse
Samsung E60 (modèle SNE-60K, 2010), **sans soudure, sans ouvrir l'appareil et sans flasher
de firmware** : tout passe par la mémoire interne accessible en USB et par un script
lancé au démarrage.

> **Version V1.2** : au démarrage, un menu propose **KOReader** (bouton Page suivante) ou
> l'**interface Samsung** (bouton Page précédente, ou automatiquement après 10 s).
> Le menu est installé de façon permanente et ses trois chemins sont validés sur la liseuse.
> Plus besoin de telnet. KOReader fonctionne (écran, boutons, stylet) et l'on revient à
> l'interface Samsung en quittant.
>
> Nouveau, **expérimental** : un **second noyau** a été démarré depuis la mémoire vive, sans rien
> flasher ([docs/noyau.md](docs/noyau.md)). Un seul essai réussi à ce jour ; inutile pour KOReader.

<p align="center">
<img src="docs/photos/menu_demarrage_clavier.jpg" alt="Menu de démarrage KOReader / Samsung sur la liseuse" width="320">
<img src="docs/photos/lancement_koreader.jpg" alt="Lancement de KOReader depuis le menu" width="320">
</p>

## Objectif

Donner une seconde vie à une liseuse de 2010 (Linux 2.6.29.4, 256 Mo de RAM, écran e-ink
600x800 en 16 niveaux de gris, stylet Hanwang) en y faisant tourner un lecteur moderne,
tout en gardant intact le logiciel Samsung d'origine (« MainApp »).

## État (V1.2)

| Fonction | État |
|---|---|
| **Menu de démarrage « KOReader ou Samsung »**, sans telnet ([docs/menu.md](docs/menu.md)) | ✅ permanent ; Next, Prev et délai de 10 s validés sur la liseuse |
| Écran (pilote `s3c_epd`, rafraîchissements complets et partiels) | ✅ |
| Boutons (pavé directionnel, OK, Retour, Menu, Accueil, pages, volume) | ✅ |
| Stylet dans KOReader (toucher, glisser, appui long) via `tsp2ev` | ✅ |
| Quitter KOReader → retour à l'interface Samsung | ✅ |
| Date et heure système (horloge RTC corrigée) | ✅ |
| Démarrage d'un second noyau, **expérimental** ([docs/noyau.md](docs/noyau.md)) | 🧪 réussi une fois avec `e60boot` v0.5, à répéter ; USB absent dans le second noyau |

**Limites connues de la V1.2**

- Le menu apparaît une dizaine de secondes **après** l'écran d'accueil Samsung (il attend
  que l'interface Samsung soit dans un état sûr avant de l'arrêter), soit environ 12 s.
- Le menu n'apparaît qu'après une **extinction complète** (appui long), pas au réveil d'une
  simple mise en veille (appui court).
- Le **Wi-Fi est coupé** pendant KOReader (nécessaire pour libérer le stylet, voir
  [docs/stylet.md](docs/stylet.md)) ; il faut le réactiver dans l'interface Samsung ensuite.
- Pas de mise en veille (le bouton marche/arrêt est neutralisé dans KOReader), pas
  d'indication de batterie.
- La gomme du stylet n'est pas utilisée.

**Problèmes ouverts, non expliqués** (vus une fois chacun, détails dans
[docs/menu.md](docs/menu.md#problèmes-ouverts-non-expliqués))

- Un démarrage est resté bloqué sur la barre de progression Samsung pleine ; un appui long a
  suffi pour redémarrer normalement. Cause inconnue.
- Le disque USB n'est pas apparu une fois ; il est revenu après désactivation du menu et un
  redémarrage complet. Cause non établie.

## Contenu du dépôt

```
README.md            ce document
LICENSE              AGPL-3.0 (texte complet)
MD5SUMS              empreintes des fichiers installés sur la liseuse (chemins relatifs à /home)
docs/                documentation détaillée (matériel, écran, boutons, stylet, KOReader,
                     menu de démarrage, telnet, date, noyau, journal des tests, sécurité)
docs/photos/         photos de la liseuse (menu, lancement de KOReader, retour Samsung)
src/epdtest/         outil de test de l'écran (C sans libc) + build.sh
src/tsp2ev/          pont stylet -> événements input (C sans libc) + build.sh
src/menu_e60/        programme du menu de démarrage (C sans libc, police DejaVu intégrée)
src/noyau/           EXPÉRIMENTAL : modules noyau e60_k3 et e60boot, tests sur PC (GPL-2.0)
koreader-port/       fichiers à copier dans /home de la liseuse (mêmes chemins) :
  E60/               lanceur de KOReader, script du menu, scripts de test
  koreader/          fichiers ajoutés/modifiés dans KOReader
  patches/           le correctif de frontend/device.lua sous forme de diff
scripts/Custom/      scripts exécutés au démarrage (mod « bohwaz » du firmware) :
                     telnet (customrun.sh), essai unique du menu (customrun_menu_test.sh)
scripts/phase2/      permarun.sh : menu à chaque démarrage (installation permanente)
tests/menu/          simulation du démarrage avec menu sur PC (qemu-arm + BusyBox)
```

Aucun binaire n'est fourni : `epdtest`, `tsp2ev` et `menu_e60` se reconstruisent avec
leur `build.sh` (empreintes attendues dans
[docs/koreader.md](docs/koreader.md#empreintes-des-binaires) et [docs/menu.md](docs/menu.md)).
Les modules de `src/noyau/` ne sont pas fournis compilés non plus.
Ni le paquet KOReader, ni les binaires ou firmwares Samsung ne sont inclus.

## Prérequis

- Une Samsung E60 dont le firmware exécute `/home/Custom/customrun.sh` au démarrage
  (firmware 1002.0 avec la modification « bohwaz », voir [docs/telnet.md](docs/telnet.md)).
- Un ordinateur avec un compilateur croisé `arm-linux-gnueabi-gcc` (pour `tsp2ev` et
  `menu_e60`).
- Le paquet officiel **KOReader `kindle-legacy`** (testé : v2026.07.1), téléchargé depuis
  la page *Releases* de KOReader.
- Pour la console telnet (facultative depuis la V1) : un réseau Wi-Fi domestique de
  confiance (la console n'a **pas de mot de passe**).

## Installation (résumé)

Détails : [docs/koreader.md](docs/koreader.md).

1. Brancher la liseuse en USB : la mémoire interne (`/home` sur la liseuse) apparaît
   comme un disque.
2. Décompresser le paquet KOReader `kindle-legacy` et copier son dossier `koreader/`
   à la racine du disque (→ `/home/koreader`).
3. Copier par-dessus le contenu de `koreader-port/` (→ `/home/E60/...` et
   `/home/koreader/...`), plus `tsp2ev` compilé dans `E60/`.
4. Vérifier les empreintes **sur le disque USB** avant d'éjecter :
   `md5sum -c MD5SUMS` (depuis la racine du disque, après y avoir copié `MD5SUMS`).
   Sur macOS : `md5 -r` puis comparaison.
5. Menu de démarrage (V1) : copier aussi `menu_e60` (compilé) et `menu_demarrage.sh` dans
   `E60/`, puis `scripts/Custom/customrun_menu_test.sh` sous le nom `Custom/customrun.sh`
   (essai unique), et enfin, une fois l'essai validé, `scripts/phase2/permarun.sh` sous
   le nom `Custom/permarun.sh` (permanent). Détails : [docs/menu.md](docs/menu.md).
6. Pour la console seule (sans menu) : copier `scripts/Custom/customrun.sh` et
   `telnet.sh` dans `Custom/`.
7. Éjecter proprement, redémarrer la liseuse.

## Lancement

**Avec le menu de démarrage (V1)** : allumer la liseuse après une extinction complète
(appui long) ; après l'écran d'accueil Samsung, le menu apparaît. **Page suivante** (Next) =
KOReader, **Page précédente** (Prev) = interface Samsung, rien pendant 10 s = interface Samsung. Pour ne plus afficher le menu :
créer le fichier vide `E60/MENU_OFF` sur le disque USB. Journal : `/home/E60/menu.log`.

**Depuis telnet** (toujours possible) (`telnet <IP_DE_LA_LISEUSE>`) :

```sh
setsid nohup sh /home/E60/lancer_koreader.sh </dev/null >/dev/null 2>&1 &
```

La session telnet est coupée (le Wi-Fi est arrêté pour libérer le stylet). KOReader
apparaît après quelques secondes. Pour en sortir : menu de KOReader → **Exit** (Quitter) ;
l'interface Samsung revient d'elle-même. Journal : `/home/E60/koreader.log`.

Variante boutons seuls (Wi-Fi et telnet conservés) :

```sh
KO_E60_STYLET=0 setsid nohup sh /home/E60/lancer_koreader.sh </dev/null >/dev/null 2>&1 &
```

## Photos

| Menu de démarrage | Après « Page suivante » | Après « Page précédente » ou 10 s |
|---|---|---|
| <img src="docs/photos/menu_demarrage.jpg" alt="Menu de démarrage" width="240"> | <img src="docs/photos/lancement_koreader.jpg" alt="Lancement de KOReader" width="240"> | <img src="docs/photos/retour_samsung.jpg" alt="Retour à l'interface Samsung" width="240"> |

## Feuille de route

- ~~**V1** : menu au démarrage « KOReader ou Samsung »~~ : fait (Samsung par défaut après 10 s).
- ~~**V1.1** : installation permanente du menu (phase 2), test du bouton Prev~~ : fait.
- Comprendre les deux problèmes ouverts (démarrage bloqué, disque USB absent).
- Niveau de batterie dans KOReader.
- Mise en veille / réveil.
- Wi-Fi pendant KOReader (aujourd'hui coupé pour libérer le stylet).
- Plus tard : gomme du stylet.
- ~~**V1.2** : premier démarrage d'un second noyau depuis la mémoire vive~~ : fait une fois,
  expérimental ([docs/noyau.md](docs/noyau.md)).
- Second noyau, dans l'ordre : corriger l'USB, répéter l'essai, puis essayer un noyau modifié.
- Envisagé : projet « Notes » (écriture au stylet).

## Sécurité

Lire [docs/securite.md](docs/securite.md) **avant** toute manipulation. En particulier :
ne jamais dessiner à l'écran pendant que l'interface Samsung tourne (le menu de démarrage
attend l'arrêt complet de MainApp avant d'afficher quoi que ce soit), ne jamais
`kill -9` sur `tsp2ev`, ne jamais toucher aux partitions système (dont
`/dev/mmcblk0p7`, le noyau de secours) ni aux fichiers de mise à jour du firmware. Le saut vers
un second noyau (`e60boot`) reste expérimental : il peut figer la liseuse et obliger à retirer la
batterie ([docs/noyau.md](docs/noyau.md)).

## Crédits

- [KOReader](https://github.com/koreader/koreader) et ses contributeurs : tout le lecteur,
  le paquet `kindle-legacy` (glibc ≤ 2.5) qui tourne tel quel sur l'E60.
- Le projet communautaire *e60-open* et la modification « bohwaz » du firmware, qui ont
  documenté la liseuse et ouvert la porte aux scripts personnels.
- Samsung, pour les sources GPL du noyau (pilotes `s3c_epd` et `s5pc100_tsp`), lues pour
  comprendre les ioctls.

## Licence

AGPL-3.0-or-later (voir [LICENSE](LICENSE)). Les glyphes de police intégrés à `menu_e60`
(`src/menu_e60/font_data.h`) sont dérivés de DejaVu Sans Bold (licence Bitstream Vera /
DejaVu, voir [src/menu_e60/FONT_LICENSE.txt](src/menu_e60/FONT_LICENSE.txt)). Les fichiers dérivés de KOReader
(`koreader-port/koreader/...`, le correctif de `frontend/device.lua`) sont sous AGPL-3.0
comme KOReader. Voir [koreader-port/README.md](koreader-port/README.md).

Exception : le contenu de `src/noyau/` (modules noyau, tests et correctif du noyau vanilla) est
une œuvre séparée, sous **GPL-2.0** seulement comme le noyau Linux ; voir
[src/noyau/LICENSE.GPL-2.0](src/noyau/LICENSE.GPL-2.0).

## Avertissement

Projet personnel, **sans garantie**. Vous l'utilisez **à vos risques et périls** : une
erreur de manipulation peut figer la liseuse (retrait de la batterie nécessaire) ou, en
cas de non-respect des règles de sécurité, l'endommager. Ce projet n'est affilié ni à
Samsung, ni au projet KOReader.
