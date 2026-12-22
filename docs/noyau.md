# Exploration du noyau (expérimental)

> **ATTENTION : expérimental, le saut réel ne fonctionne pas.** L'unique essai de démarrage
> d'un second noyau sur la liseuse a **figé l'appareil** : il a fallu **retirer la batterie**.
> Aucun dégât constaté, mais la cause n'est pas connue. Rien de tout cela n'est nécessaire
> pour utiliser KOReader ou le menu de démarrage.
>
> - **`/dev/mmcblk0p7` contient le noyau de secours : ne jamais y toucher.**
> - `/dev/mmcblk0p6` (noyau normal) est seulement **lu**, jamais écrit.

## But

Savoir s'il est possible de démarrer un autre noyau depuis le système Samsung, uniquement en
mémoire vive (à la manière de kexec), sans soudure et sans rien flasher.

## Résumé

| Étape | Contenu | Résultat |
|---|---|---|
| K1 | diagnostic du noyau en place (lecture seule) | ✅ |
| K2 | recherche des sources GPL du noyau Samsung | ✅ |
| K3 | noyau reconstruit, module de test `e60_k3` chargé puis déchargé sur la liseuse | ✅ |
| K4 | module `e60boot` (« second boot ») validé dans QEMU | ✅ 3 essais sur 3 |
| K5a | `e60boot` sur la liseuse : chargement et `check`, **sans saut** | ✅ |
| K5b | `e60boot` sur la liseuse : **saut réel** | ❌ liseuse figée |

Une version 0.4 d'`e60boot` est en préparation.

## K1 : le noyau en place

- Linux 2.6.29.4 (septembre 2010, gcc 4.2.2), matériel `SNE-60K`, Cortex-A8.
- Ligne de commande :
  `root=/dev/mmcblk0p1 rootfstype=squashfs init=/linuxrc console=ttySAC0,115200 mem=256M`.
- RAM : 0x20000000 à 0x2fffffff. Pas de `/proc/mtd`, `/proc/config.gz` ni `/proc/atags`.
- **kexec absent** (`sys_kexec_load` = `sys_ni_syscall`).
- Modules externes acceptés ; vermagic `2.6.29.4 mod_unload ARMv7`.

Partitions du noyau (en-têtes lus sur la liseuse) :

| Partition | Contenu | Règle |
|---|---|---|
| `mmcblk0p6` | uImage Linux 2.6.29.4, 1 692 764 octets : noyau normal, identique au `kernel.bin` de *e60-open* | lecture seule |
| `mmcblk0p7` | uImage de 1 162 620 octets : **noyau de secours** | **ne jamais y toucher** |

## K2 : les sources

Le paquet GPL de Samsung se trouve, découpé en patches, dans l'archive Google Code du projet
communautaire *e60-open* :

- page du projet : <https://code.google.com/archive/p/e60-open>
- archive (174 Mo) :
  <https://storage.googleapis.com/google-code-archive-source/v2/code.google.com/e60-open/source-archive.zip>

Les patches de `patches/kernel/` s'appliquent sur un noyau 2.6.29.4 vanilla. Configuration de
l'E60 : `config_rfs`. Points utiles : `CONFIG_KEXEC` et `CONFIG_MODVERSIONS` désactivés, machine
`SMDKC100` (numéro 1826), noyau chargé à 0x20008000, ATAG à 0x20000100. Le Wi-Fi (`dhd.ko`) et
le système de fichiers RFS ne sont fournis qu'en binaire.

Ni cette archive, ni les images qu'elle contient ne sont reprises dans ce dépôt.

## K3 : un module compilé soi-même est accepté

Le noyau a été reconstruit : 2.6.29.4 vanilla + les 31 patches Samsung de la liste `series`,
avec `config_rfs`. La configuration produite (`auto.conf`) et `Module.symvers` sont identiques à
ceux de Samsung. Compilateur : gcc 13.3 `arm-linux-gnueabi`, ce qui demande un fichier
`include/linux/compiler-gcc13.h` (qui inclut `compiler-gcc4.h`) et les options `KCFLAGS`
données dans les `Makefile`.

Le module [`e60_k3`](../src/noyau/e60_k3/e60_k3.c) affiche un message au chargement et au
déchargement, rien d'autre. Sur la liseuse, `insmod` puis `rmmod` ont réussi.

```sh
cd src/noyau/e60_k3
make KDIR=/chemin/vers/linux-2.6.29.4
arm-linux-gnueabi-strip --strip-debug e60_k3.ko
```

## K4 : le module `e60boot`

`e60boot` reçoit un zImage (et un initrd facultatif) par `/proc/e60boot/`, prépare tout en
mémoire vive, puis coupe la MMU et les caches, recopie l'image et saute dedans. Il est écrit de
zéro et **n'écrit sur aucun périphérique bloc**. Conception, paramètres, interface et risques :
[README_K4.md](../src/noyau/e60boot/README_K4.md).

```sh
cd src/noyau/e60boot
make e60 E60_KDIR=/chemin/vers/linux-2.6.29.4
# attendu : 6324174624557487095fac784d799397  out_e60/e60boot.ko
```

Test dans QEMU (machine `realview-pb-a8`, noyau 2.6.29.4 vanilla) : **3 essais réussis sur 3**,
chacun avec 4 sauts enchaînés ([RESUME.txt](../src/noyau/e60boot/tests/RESUME.txt)).

**Limite importante** : QEMU ne simule ni les caches (dont le L2), ni l'écran, ni la mémoire
MMC, ni le Wi-Fi de l'E60. Ce test valide la logique du module, pas son comportement sur la
vraie liseuse, comme K5b l'a montré.

### Défaut connu de la version 0.3

Les fonctions d'écriture de `cmdline` et `go` retirent le retour à la ligne final, puis renvoient
le nombre d'octets **après** ce retrait. Le programme appelant croit l'écriture incomplète et
réécrit le `\n` seul :

- `cmdline` : la ligne de commande est **effacée** ;
- `go` : après un `check`, le `\n` seul est refusé (« chaine de confirmation incorrecte »),
  sans conséquence.

Contournement : écrire **sans retour à la ligne**, avec `printf` et non `echo` :

```sh
printf '%s' "root=/dev/mmcblk0p1 ..." > /proc/e60boot/cmdline
printf '%s' check > /proc/e60boot/go
```

Le code publié est celui qui a été essayé, défaut compris.

## K5a : vérification sans saut (réussie)

Sur la liseuse : module chargé (machine 1826 reconnue), noyau de `mmcblk0p6` sans son en-tête de
64 octets chargé en mémoire (1 692 764 octets, crc32 `308aedef`), verdict « PRET », `check`
réussi (tout est préparé, puis libéré, sans saut), `rmmod` correct.

## K5b : saut réel (échoué)

Un seul essai, le 22 décembre 2026 :

- la liseuse s'est **figée**, l'écran gardant la dernière image de MainApp, sans réponse au ping ;
- le second noyau n'a **jamais atteint `rcS`** : le `customrun.sh` posé avant le saut n'a été
  exécuté qu'au redémarrage suivant ;
- après **retrait de la batterie**, démarrage normal, menu compris ; horloge intacte, aucun
  dégât constaté.

**La cause n'est pas connue.** Le blocage se situe entre le saut et l'init du second noyau. Ce
ne sont que des hypothèses, aucune n'est vérifiée :

- trampoline ou décompresseur du noyau ;
- caches, en particulier le L2, que QEMU ne simule pas ;
- état de l'écran, de la MMC ou du contrôleur d'interruptions laissé par le premier noyau.

**Ne pas refaire ce saut** en espérant un autre résultat avec la version 0.3.

## Licence

Les fichiers de `src/noyau/` (modules, outils de test, correctif du noyau vanilla) sont sous
**GPL-2.0** seulement, comme le noyau Linux : voir
[LICENSE.GPL-2.0](../src/noyau/LICENSE.GPL-2.0). Ce sont des œuvres séparées du reste du dépôt,
qui est sous AGPL-3.0.
