# KOReader sur Samsung E60 (SNE-60K, 2010) — V0

Portage **non officiel** de [KOReader](https://github.com/koreader/koreader) sur la liseuse
Samsung E60 (modèle SNE-60K, 2010), **sans soudure, sans ouvrir l'appareil et sans flasher
de firmware** : tout passe par la mémoire interne accessible en USB et par une console
telnet lancée au démarrage.

> **Version V0** : KOReader fonctionne (écran, boutons, stylet) et l'on revient à
> l'interface Samsung en quittant. Le lancement se fait encore depuis telnet.

## Objectif

Donner une seconde vie à une liseuse de 2010 (Linux 2.6.29.4, 256 Mo de RAM, écran e-ink
600x800 en 16 niveaux de gris, stylet Hanwang) en y faisant tourner un lecteur moderne,
tout en gardant intact le logiciel Samsung d'origine (« MainApp »).

## État (V0)

| Fonction | État |
|---|---|
| Écran (pilote `s3c_epd`, rafraîchissements complets et partiels) | ✅ |
| Boutons (pavé directionnel, OK, Retour, Menu, Accueil, pages, volume) | ✅ |
| Stylet dans KOReader (toucher, glisser, appui long) via `tsp2ev` | ✅ |
| Quitter KOReader → retour à l'interface Samsung | ✅ |
| Date et heure système (horloge RTC corrigée) | ✅ |

**Limites connues de la V0**

- Lancement **depuis une session telnet** (pas encore de menu au démarrage).
- Le **Wi-Fi est coupé** pendant KOReader (nécessaire pour libérer le stylet, voir
  [docs/stylet.md](docs/stylet.md)) ; il faut le réactiver dans l'interface Samsung ensuite.
- Pas de mise en veille (le bouton marche/arrêt est neutralisé dans KOReader), pas
  d'indication de batterie.
- La gomme du stylet n'est pas utilisée.

## Contenu du dépôt

```
README.md            ce document
LICENSE              AGPL-3.0 (texte complet)
MD5SUMS              empreintes des fichiers installés sur la liseuse (chemins relatifs à /home)
docs/                documentation détaillée (matériel, écran, boutons, stylet, KOReader,
                     telnet, date, journal des tests, règles de sécurité)
src/epdtest/         outil de test de l'écran (C sans libc) + build.sh
src/tsp2ev/          pont stylet -> événements input (C sans libc) + build.sh
koreader-port/       fichiers à copier dans /home de la liseuse (mêmes chemins) :
  E60/               lanceur, scripts de test
  koreader/          fichiers ajoutés/modifiés dans KOReader
  patches/           le correctif de frontend/device.lua sous forme de diff
scripts/Custom/      lanceur telnet exécuté au démarrage (mod « bohwaz » du firmware)
```

Aucun binaire n'est fourni : `epdtest` et `tsp2ev` se reconstruisent avec `build.sh`
(empreintes attendues dans [docs/koreader.md](docs/koreader.md#empreintes-des-binaires)).
Ni le paquet KOReader, ni les binaires ou firmwares Samsung ne sont inclus.

## Prérequis

- Une Samsung E60 dont le firmware exécute `/home/Custom/customrun.sh` au démarrage
  (firmware 1002.0 avec la modification « bohwaz », voir [docs/telnet.md](docs/telnet.md)).
- Un ordinateur avec un compilateur croisé `arm-linux-gnueabi-gcc` (pour `tsp2ev`).
- Le paquet officiel **KOReader `kindle-legacy`** (testé : v2026.07.1), téléchargé depuis
  la page *Releases* de KOReader.
- Un réseau Wi-Fi domestique de confiance (la console telnet n'a **pas de mot de passe**).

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
5. Pour la console : copier `scripts/Custom/customrun.sh` et `telnet.sh` dans `Custom/`.
6. Éjecter proprement, redémarrer la liseuse, activer le Wi-Fi dans l'interface Samsung.

## Lancement

Depuis telnet (`telnet <IP_DE_LA_LISEUSE>`) :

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

## Feuille de route

- **V1** : menu au démarrage « KOReader ou Samsung » (boutons, Samsung par défaut après 10 s).
- Niveau de batterie dans KOReader.
- Mise en veille / réveil.
- Plus tard : Wi-Fi pendant KOReader, gomme du stylet.

## Sécurité

Lire [docs/securite.md](docs/securite.md) **avant** toute manipulation. En particulier :
ne jamais dessiner à l'écran pendant que l'interface Samsung tourne, ne jamais
`kill -9` sur `tsp2ev`, ne jamais toucher aux partitions système ni aux fichiers de
mise à jour du firmware.

## Crédits

- [KOReader](https://github.com/koreader/koreader) et ses contributeurs : tout le lecteur,
  le paquet `kindle-legacy` (glibc ≤ 2.5) qui tourne tel quel sur l'E60.
- Le projet communautaire *e60-open* et la modification « bohwaz » du firmware, qui ont
  documenté la liseuse et ouvert la porte aux scripts personnels.
- Samsung, pour les sources GPL du noyau (pilotes `s3c_epd` et `s5pc100_tsp`), lues pour
  comprendre les ioctls.

## Licence

AGPL-3.0-or-later (voir [LICENSE](LICENSE)). Les fichiers dérivés de KOReader
(`koreader-port/koreader/...`, le correctif de `frontend/device.lua`) sont sous AGPL-3.0
comme KOReader. Voir [koreader-port/README.md](koreader-port/README.md).

## Avertissement

Projet personnel, **sans garantie**. Vous l'utilisez **à vos risques et périls** : une
erreur de manipulation peut figer la liseuse (retrait de la batterie nécessaire) ou, en
cas de non-respect des règles de sécurité, l'endommager. Ce projet n'est affilié ni à
Samsung, ni au projet KOReader.
