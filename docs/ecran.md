# Écran : framebuffer `s3c_epd`

*English version: [en/ecran.md](en/ecran.md)*

## Caractéristiques mesurées (`epdtest info`)

- `/dev/fb0`, id `s3c_epd`, 600x800, **4 bits/pixel**, `line_length` 300 octets,
  `smem_len` 240000, visual 0, grayscale 0.
- **Polarité** : octet `0x00` = noir, `0xFF` = blanc (mire `epdtest mire` : sombre en haut,
  clair en bas). Identique au format BB4 de KOReader : pas d'inversion.
- **Ordre des quartets** : pixel d'abscisse paire dans le quartet **haut** (bits 7..4),
  comme le BB4 natif de KOReader (diagonale de 1 px nette avec `test_e60.lua`).
  → `NIBBLE_SWAP = false` dans `framebuffer_s3cepd.lua` (option de secours :
  `KO_E60_NIBBLE_SWAP=1`).

## Gris : 16 niveaux acceptés, 8 montrés

Le framebuffer a 4 bits par pixel, donc 16 valeurs. **L'appareil n'en montre que 8** : deux valeurs voisines donnent le
même gris (0 et 1, 2 et 3… 14 et 15).

<p><img src="photos/affichage_mire.jpg" alt="Mire de lecture affichée sur la liseuse : 16 cases numérotées, visibles par paires de même gris" width="380"></p>

*Page 4 du [carnet fictif](demo/carnet_fictif.pdf), envoyée par la version 2 de la commande du Mac. Photo de la liseuse,
redressée et recadrée.*

| Valeurs | 0, 1 | 2, 3 | 4, 5 | 6, 7 | 8, 9 | 10, 11 | 12, 13 | 14, 15 |
|---|---|---|---|---|---|---|---|---|
| Clarté sur la photo, en % du blanc de la page | 35 | 44 | 55 | 71,5 | 73 | 87 | 89,5 | 101 |

- **Mesuré sur une seule photo**, à la lumière du jour : ordres de grandeur, pas un étalonnage. L'éclairage n'est pas
  uniforme, d'où le 101 %.
- Deux couples sont presque confondus (6-7 et 8-9, 10-11 et 12-13) : il reste environ **6 gris bien distincts**.
- Le noir n'est pas noir : environ un tiers de la clarté du blanc, sur cette photo.
- **Lu dans le pilote** (`s3c_epd.c`) : `nWFGrayLevel = 8`, avec le commentaire « 8 for WD Waveform, 16 for WE
  Waveform ». L'onde est la suite d'impulsions qui déplace l'encre. Au démarrage, le pilote choisit l'onde WD, à 8 gris ;
  aucun appel activant l'onde WE n'a été trouvé dans ce fichier, et rien ne dit qu'elle soit présente sur cette liseuse.
- En pratique : convertir les images vers ces 8 gris, avec un tramage pour les photos. Les fichiers gardent 16 valeurs.

### Avec la commande du Mac, version 3

L'écran garde ses 8 gris. La commande ([affichage.md](affichage.md#gris-et-lisibilité)) obtient les teintes intermédiaires
avec un fin quadrillage de deux gris. La même page, envoyée par la version 3 :

<p><img src="photos/affichage_mire_v3.jpg" alt="La même mire envoyée par la version 3 : 16 cases de plus en plus claires" width="380"></p>

| Niveau demandé | 0 | 1 | 2 | 3 | 4 | 5 | 6 | 7 |
|---|---|---|---|---|---|---|---|---|
| Clarté, en % du blanc | 45,7 | 48,9 | 52,1 | 54,7 | 59,8 | 61,8 | 65,7 | 69,6 |
| **Niveau demandé** | **8** | **9** | **10** | **11** | **12** | **13** | **14** | **15** |
| Clarté, en % du blanc | 74,1 | 75,5 | 78,8 | 83,3 | 88,5 | 90,6 | 97,1 | 101,1 |

- **Avant** : 16 cases visibles par 8 paires, dont deux couples de paires presque confondus. **Après** : clarté toujours
  croissante, de 0 à 15.
- Mesuré sur **une seule photo**. L'éclairage n'est pas celui de la première : **ne pas comparer les pourcentages** des
  deux tableaux, seulement l'ordre des cases.
- Restent visibles : le quadrillage, de près, et de fines stries verticales dans le dégradé continu, de cause non établie. Ces stries
  étaient déjà là avec la version 2.

> **Ne jamais essayer de changer l'onde.** Ces ioctls du pilote **écrivent dans la mémoire flash du contrôleur
> d'écran** : `FBIO_EPD_SPI_WRITE_INSTRUCTION` (`0x40044032`), `FBIO_EPD_SPI_WRITE_WAVEFORM` (`0x40044033`) et
> `FBIO_EPD_SPI_WRITE_WAVEFORM_WE` (`0x40044034`). Une écriture ratée ou inadaptée pourrait rendre l'écran
> **définitivement inutilisable** : le redémarrage n'y changerait rien, et aucune sauvegarde de cette mémoire n'existe
> ici. Aucun programme de ce dépôt ne les appelle.

## Rafraîchissement : ioctls

L'écran ne se met à jour que sur demande. Deux ioctls ont été repérés (strace de MainApp),
puis décodés dans le pilote `drivers/video/samsung/s3c_epd.c` (sources GPL Samsung) :

| ioctl | Nom | Rôle |
|---|---|---|
| `0x4004405a` = `_IOW('@', 0x5a, 4)` | `FBIO_EPD_LD_UPD_ONE_GO` | rafraîchit une zone ; argument = pointeur vers la structure ci-dessous. Bloque ≈ 1,25 s en mode complet |
| `0x40044012` = `_IOW('@', 0x12, 4)` | `FBIO_EPD_FB_PM` | gestion d'énergie du contrôleur (MainApp l'appelle après « EPD SLEEP! ») ; **non utilisé** par le portage |

Structure (24 octets, taille vérifiée par `assert` dans le pilote Lua) :

```c
struct s3c_epd_control_data_t {
    uint16_t x, y, data_x, data_y, dfmt, width, height;
    uint8_t  erase_flag, buf_index, async_mtd, overlap_check, update_only;
    int      type;   /* 0 eFULL, 1 ePART, 2 ePART_SMOOTH, 3 ePART_FASTEST, 4 ePART_CLEAR */
};
```

`dfmt = 2` (4 bpp). Le pilote copie la zone demandée depuis la mémoire `mmap`ée du
framebuffer.

## Correspondance avec KOReader (`koreader/ffi/framebuffer_s3cepd.lua`)

| Méthode KOReader | type | erase_flag |
|---|---|---|
| `refreshFullImp` | eFULL | 1 (seule combinaison vérifiée par `epdtest`) |
| `refreshFlashPartialImp`, `refreshFlashUIImp` | ePART_CLEAR | 1 |
| `refreshPartialImp`, `refreshUIImp` | ePART | 0 |
| `refreshFastImp`, `refreshA2Imp` | ePART_SMOOTH | 0 |

- Rectangles alignés horizontalement sur 8 px (2 px = 1 octet en 4 bpp).
- `ePART_FASTEST` (asynchrone) volontairement inutilisé dans KOReader (Notes l'utilise, voir plus bas) ; `async_mtd = 0` (ioctl synchrone).
- Le pilote hérite de `ffi/framebuffer_linux` (mmap, rotation logicielle gérée par KOReader).

## Durées mesurées avec Notes (22 décembre 2026)

Relevées par `notes_e60` dans `E60/notes.log`, en min / moy / max :

| Mode de Notes | type, `async_mtd` | Durée de l'ioctl | Dernier point reçu → fin de l'ioctl |
|---|---|---|---|
| doux | `ePART_SMOOTH`, 0 | 276 / 293 / 300 ms (n = 152) | 276 / 346 / 586 ms |
| rapide (défaut) | `ePART_FASTEST`, 1 | 0 / 1 / 23 ms (n = 94) | 0 / 7 / 45 ms |
| rafraîchissement complet | `eFULL`, 0 | 948 ms | – |

- **Mesuré** : le temps pendant lequel le programme est bloqué. Retard ressenti par l'utilisateur :
  environ 0,5 s en mode doux, « plus court » en mode rapide.
- **Non mesuré** : le temps de noircissement physique. En mode asynchrone, l'ioctl rend la main avant
  la fin de l'affichage : 1 ms n'est pas un temps d'affichage.
- **Lu dans le pilote** : `ePART_SMOOTH` et `ePART_FASTEST` utilisent une onde qui ne va que vers le
  noir ou le blanc. Notes dessine donc sans gris.
- **Hypothèse** : après une gomme ou une annulation, une mise à jour peut contredire la précédente
  encore en cours ; d'où une passe de rattrapage après 0,4 s de repos.

## Outils de test

- `src/epdtest` : `epdtest info` (lecture seule), `epdtest mire` (16 bandes, une par valeur,
  vues par paires, + rafraîchissement eFULL), `epdtest rafraichir`. C sans libc, appels système directs.
- `koreader-port/E60/test_e60.lua` : test LuaJIT pur (diagonale, bloc noir, 16 barres),
  paramètres `type`, `erase_flag`, `full|zone`.

## Règle impérative

**Ne jamais dessiner pendant que MainApp tourne.** Lors du premier essai de la mire,
MainApp actif n'a pas redessiné l'écran puis la liseuse s'est figée (retrait de la
batterie nécessaire). Tous les outils supposent MainApp arrêté au préalable.
