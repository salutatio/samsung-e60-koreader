# Portage KOReader : fichiers, installation, lancement

*English version: [en/koreader.md](en/koreader.md)*

## Principe

- Paquet officiel **KOReader `kindle-legacy` v2026.07.1**, utilisé **tel quel** (binaires
  non recompilés). Empreinte du zip testé :
  `53cc4767860172d78b5dfc2f352a0cdb  koreader-kindle-legacy-v2026.07.1.zip`.
- Ajout d'un « device » `samsunge60` dans KOReader, sélectionné par la variable
  d'environnement `KO_E60=1` que pose le lanceur (aucune détection automatique, pour ne
  jamais perturber les autres appareils).
- Un pilote d'écran Lua pour `s3c_epd`, un pont stylet en C (`tsp2ev`), et un lanceur
  shell qui arrête puis relance l'interface Samsung.

## Fichiers du portage (chemins relatifs à `/home` sur la liseuse)

| Fichier | Rôle |
|---|---|
| `koreader/frontend/device.lua` | fichier KOReader modifié : 5 lignes au début de `probeDevice()` (voir `koreader-port/patches/frontend_device.lua.diff`) |
| `koreader/frontend/device/samsunge60/device.lua` | description de l'appareil : écran, boutons (`event0`), stylet (FIFO de tsp2ev), pas de veille, pas de batterie |
| `koreader/frontend/device/samsunge60/event_map.lua` | codes des boutons → touches KOReader |
| `koreader/ffi/framebuffer_s3cepd.lua` | pilote d'écran (ioctl `0x4004405a`), voir [ecran.md](ecran.md) |
| `E60/lancer_koreader.sh` | lanceur (BusyBox ash) |
| `E60/tsp2ev` | pont stylet, **à compiler** (`src/tsp2ev/build.sh`) |
| `E60/test_e60.lua` | test d'affichage LuaJIT autonome |
| `E60/test_stylet.sh` | test du stylet (`tsp2ev --afficher`) |
| `Custom/epdtest` | outil de test de l'écran, **à compiler** (`src/epdtest/build.sh`), facultatif |

## Empreintes des binaires

Compilés avec `arm-linux-gnueabi-gcc` 13.3.0 (Ubuntu 24.04) ; la compilation est
reproductible (les empreintes ont été retrouvées à l'identique lors de la
préparation de ce dépôt) :

| Binaire | md5 |
|---|---|
| `tsp2ev` (`src/tsp2ev/build.sh`) | `7024f98d89126360b655243fe1f6eb9e` |
| `epdtest` (`src/epdtest/build.sh`) | `6eea9b48b899c180c34baf0abbf272da` |
| `menu_e60` (`src/menu_e60/build.sh`, V1.3, voir [menu.md](menu.md)) | `49dd61a87809f3b659d696346703ac93` |
| `notes_e60` (`src/notes_e60/build.sh`, V1.3, voir [notes.md](notes.md)) | `3dfe09d0086a3dc295aeb7110a609c48` |
| `tsp2ev_notes` (`src/tsp2ev_notes/build.sh`, V1.3, voir [stylet.md](stylet.md#variante-tsp2ev_notes-v13)) | `adffa0c999b34b6fabb00f63e3451ca1` |
| `dropbear` (`src/ssh/build.sh`, V1.4, voir [ssh.md](ssh.md#construire-dropbear)) | `be3bc4c81570bbaf437cbc4334a63d97` |
| `affiche_e60` (`src/affiche_e60/build.sh`, V1.5, voir [affichage.md](affichage.md#installation)) | `fe4af97aa2c85b05dfd863ad42ae2727` |

`src/tsp2ev/build.sh test` compile aussi un test unitaire de la traduction pour le PC
(attendu : `TEST REUSSI (0 echec(s))`).

## Installation

1. **Compiler** : `sh src/tsp2ev/build.sh` (et éventuellement `sh src/epdtest/build.sh`) ;
   vérifier les md5 ci-dessus.
2. **Brancher la liseuse en USB.** Ne pas la brancher pendant qu'un script écrit dans
   `/home`.
3. **KOReader** : décompresser le zip `kindle-legacy` ; copier le dossier `koreader/` à la
   racine du disque. Sur macOS, éviter les fichiers `._*` (par exemple
   `COPYFILE_DISABLE=1`, ou `dot_clean` après copie).
4. **Portage** : copier `koreader-port/E60/` vers `E60/` et `koreader-port/koreader/` par
   dessus `koreader/` (remplace `frontend/device.lua`, ajoute les autres fichiers), puis
   `tsp2ev` compilé dans `E60/`.
5. **Vérifier** : copier `MD5SUMS` à la racine du disque et lancer `md5sum -c MD5SUMS`
   (Linux) depuis cette racine. Sur macOS : `md5 -r <fichier>` et comparer. Toutes les
   lignes des fichiers installés doivent être « OK » (exceptions : voir le [README](../README.fr.md#installation-résumé)).
6. Éjecter proprement, redémarrer, activer le Wi-Fi, se connecter en telnet
   ([telnet.md](telnet.md)).

## Lancement

```sh
setsid nohup sh /home/E60/lancer_koreader.sh </dev/null >/dev/null 2>&1 &
```

Étapes du lanceur :

1. Sauve l'environnement de MainApp (`/home/E60/mainapp.env`), l'arrête (TERM, puis
   KILL après 5 s) ; abandon si MainApp ne s'arrête pas.
2. Stylet : arrête `udhcpc`/`wpa_supplicant` (Wi-Fi coupé), vérifie l'état B
   (`tsp2ev --verifier`), démarre `tsp2ev --fifo /tmp/e60_tsp.fifo`. En cas d'échec :
   boutons seuls.
3. `./luajit ./reader.lua /home/Books` avec `KO_E60=1` (relancé tant que le code de
   sortie vaut 85 = redémarrage demandé par KOReader).
4. Arrête `tsp2ev` (SIGTERM, **jamais kill -9**), vérifie le retour à l'état B.
5. Relance **toujours** MainApp avec son environnement d'origine.

Variables : `KO_E60_STYLET=0` (boutons seuls, Wi-Fi intact), `KO_E60_DEBUG=1`
(`reader.lua -d`), `KO_E60_NIBBLE_SWAP=1` (ordre des quartets inversé, secours).

Journaux : `/home/E60/koreader.log` (lanceur), `/home/E60/tsp2ev.log`,
`/home/koreader/crash.log` (KOReader). Lire avec `cat`/`tail`, **pas `tail -f`** en
telnet (bloque la session).

## Revenir en arrière

- Boutons seuls sans rien réinstaller : `KO_E60_STYLET=0` (ci-dessus).
- Désinstaller : supprimer `/home/koreader` et `/home/E60` (les pages de Notes sont à part, dans
  `/home/Notes_E60`). Le système Samsung n'est
  jamais modifié (tout est dans `/home`).

## Paramètres de l'appareil côté KOReader (extrait)

`display_dpi = 167`, `hasKeys`, `hasDPad`, `isTouchDevice` (si la FIFO existe),
`hasMultitouch = no`, `hasBattery = no`, `hasWifiToggle = no`, `canSuspend = no`,
`canUseCBB = no` (le blitbuffer C ne gère pas le BB4), `canUseWAL = no` (RFS/vieux noyau).
