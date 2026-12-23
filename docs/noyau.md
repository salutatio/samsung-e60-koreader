# Exploration du noyau (expérimental)

*English version: [en/noyau.md](en/noyau.md)*

> **ATTENTION : expérimental, à vos risques.** Un second noyau a été démarré depuis la mémoire
> vive **deux fois sur deux** (`e60boot` v0.5, 22 décembre 2026).
> Une version précédente (v0.3) avait **figé l'appareil** : il avait fallu **retirer la
> batterie**, sans dégât constaté. Cela peut se reproduire. Rien de tout cela n'est nécessaire
> pour utiliser KOReader ou le menu de démarrage.
>
> - **`/dev/mmcblk0p7` contient le noyau de secours : ne jamais y toucher.**
> - `/dev/mmcblk0p6` (noyau normal) est seulement **lu**, jamais écrit.
> - **Rien n'est écrit dans les partitions du noyau ou du système** : tout redémarrage normal
>   relance le noyau d'origine.

## But

Savoir s'il est possible de démarrer un autre noyau depuis le système Samsung, uniquement en
mémoire vive (à la manière de kexec), sans soudure et sans rien flasher.

## Résumé

| Étape | Contenu | Résultat |
|---|---|---|
| K1 | diagnostic du noyau en place (lecture seule) | ✅ |
| K2 | recherche des sources GPL du noyau Samsung | ✅ |
| K3 | noyau reconstruit, module de test `e60_k3` chargé puis déchargé sur la liseuse | ✅ |
| K4 | module `e60boot` (« second boot ») v0.3 validé dans QEMU | ✅ 3 essais sur 3 |
| K5a | v0.3 sur la liseuse : chargement et `check`, **sans saut** | ✅ |
| K5b | v0.3 sur la liseuse : saut vers un noyau | ❌ liseuse figée |
| K6b, v0.4 | saut vers une charge de test, puis reset automatique par watchdog | ✅ saut et reset ; ❌ préparation de l'écran |
| K6b, v0.5 | même essai | ✅ écran compris |
| K6c, v0.5 | saut vers un noyau | ✅ **second noyau démarré**, 2 essais sur 2 |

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
| `mmcblk0p6` | uImage Linux 2.6.29.4, 1 692 828 octets, en-tête compris : noyau normal, identique au `kernel.bin` de *e60-open* | lecture seule |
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
zéro et **n'écrit sur aucun périphérique bloc**. Conception, paramètres, témoins et risques :
[README.md du module](../src/noyau/e60boot/README.md).

La v0.3 a réussi 3 essais sur 3 dans QEMU (machine `realview-pb-a8`, noyau 2.6.29.4 vanilla). La
v0.5 aussi, avec en plus un saut vers la charge de test
([RESUME.txt](../src/noyau/e60boot/tests/RESUME.txt)).

**Limite importante** : QEMU ne simule ni les caches (dont le L2), ni l'écran, ni la mémoire
MMC, ni le Wi-Fi de l'E60. Ce test valide la logique du module, pas son comportement sur la
vraie liseuse, comme K5b l'a montré.

## K5 : la v0.3 sur la liseuse

**K5a, sans saut : réussi.** Module chargé (machine 1826 reconnue), noyau de `mmcblk0p6` sans son
en-tête de 64 octets chargé en mémoire (1 692 764 octets, crc32 `308aedef`), verdict « PRET »,
`check` réussi, `rmmod` correct.

**K5b, saut réel : échoué.** Un seul essai, le 22 décembre 2026 :

- la liseuse s'est **figée**, l'écran gardant la dernière image de MainApp, sans réponse au ping ;
- le second noyau n'a **jamais atteint `rcS`** : le `customrun.sh` posé avant le saut n'a été
  exécuté qu'au redémarrage suivant ;
- après **retrait de la batterie**, démarrage normal, menu compris ; horloge intacte, aucun
  dégât constaté.

**Ne pas utiliser la v0.3.**

### Cause du blocage

Le décompresseur du noyau affiche « Uncompressing Linux... » sur le port série avant tout le reste.
Dans `plat-s3c/include/plat/uncompress.h`, sa fonction `putc()` attend une place dans la FIFO de
l'UART0 quand cette FIFO est active. Mais la taille de la FIFO (`fifo_max`) reste à 0, car
`arch_detect_cpu()` est vide pour le S5PC100 : la place n'arrive jamais et la **boucle est sans
fin**.

- Au démarrage normal, le message s'affiche : le chargeur d'amorçage laisse donc la FIFO coupée.
- Le premier noyau l'active, et rien ne la coupe avant le saut. Valeur d'UFCON lue sur la
  liseuse : `0x51`, donc FIFO active (bit 0).
- La vraie fonction `putc()` du noyau d'origine, exécutée sous `qemu-arm`, ne revient jamais avec
  cette valeur, et revient avec UFCON = 0.

La v0.5 coupe la FIFO juste avant le saut. La v0.5 diffère aussi de la v0.3 sur d'autres points
(écran, watchdog, DMA), et aucun contre-essai avec la FIFO laissée active n'a été fait.

## K6 : watchdog, témoins et second noyau

La v0.4 a ajouté de quoi observer et rattraper un saut :

- un **watchdog** armé avant le saut, qui redémarre la liseuse en cas de blocage ;
- des **éclairs du voyant bleu** à chaque étape ;
- des **témoins** dans les registres INFORM6 et INFORM7, relisibles après le redémarrage ;
- une **charge de test**, qui valide le saut sans lancer de noyau.

### K6b : saut vers la charge de test

| | v0.4 | v0.5 |
|---|---|---|
| Saut et reset automatique par watchdog | ✅ | ✅ |
| INFORM6 (`0xE0108418`) | `E60B038E` | `E60B018E` |
| INFORM7 (`0xE010841C`) | `04030000` | `14033014` |
| RST_STAT (`0xE0108300`) | 4 (watchdog) | 4 (watchdog) |
| Préparation de l'écran | ❌ code 3 | ✅ code 1 |

L'écran a demandé 20 ms ; la v0.4 n'attendait que 10 ms.

### K6c : second noyau démarré

Le 22 décembre 2026, la v0.5 a relancé depuis la RAM **le noyau d'origine de la liseuse**, relu
dans `mmcblk0p6` en lecture seule. Le démarrage est allé jusqu'au menu et à l'interface Samsung.

Preuves que c'est bien le second noyau qui tournait :

- `/proc/cmdline` contient `s3c2410_wdt.tmr_atboot=1`, option donnée seulement au second noyau ;
- INFORM6 = `E60B0170` : écran prêt, saut vers le noyau effectué ;
- le logo est apparu 12 s au plus après les éclairs, donc avant les 30 s du watchdog ;
- l'uptime de 238 s correspond à l'heure du saut : aucun reset depuis.

Second essai, le même jour : réussi aussi. Le second noyau a noté lui-même sa ligne de commande
pendant son démarrage (`tmr_atboot=1` présent), 3,6 s après son lancement. Écran, menu, telnet,
Wi-Fi et disque USB y fonctionnent.

<img src="photos/saut_second_noyau.jpg" alt="Logo et barre Samsung dessinés par-dessus les icônes de l'accueil" width="420">

Pendant le saut, le logo du second noyau se dessine **par-dessus** l'ancienne image : le noyau
compte sur le chargeur d'amorçage pour effacer l'écran, et le saut le contourne. C'est sans
gravité, et l'écran redevient net au rafraîchissement complet suivant.

### Limites

- **Deux essais seulement**, réussis tous les deux.
- **USB** : fonctionne. Le disque n'apparaissait pas au premier essai, car notre `telnet.sh` (v3)
  occupait `/home` ; script arrêté, il est apparu. Corrigé en v4 ([telnet.md](telnet.md)). La mise
  au repos du contrôleur OTG avant le saut n'était pas en cause.
- **Wi-Fi** : aucun point d'accès au début, puis accès rétabli dans le second noyau.
- **Watchdog** probablement inactif pendant une partie du démarrage du second noyau : un blocage à
  ce moment obligerait à retirer la batterie.
- Seul le noyau Samsung lui-même a été relancé, **pas encore un noyau modifié**.

### Suite prévue

1. Essayer un noyau modifié.
2. Effacer l'écran avant le saut (esthétique).

## Procédure de K6c

> **Risque** : la liseuse peut se figer et obliger à **retirer la batterie**. Avant de commencer :
> sauvegarder `/home`, charger la batterie, et vérifier que le noyau est bien celui décrit en K1.
> Ne continuer que si **chaque** contrôle donne la valeur attendue.

**1. Compiler le module** sur l'ordinateur (sources préparées comme en K3) :

```sh
cd src/noyau/e60boot
make e60 E60_KDIR=/chemin/vers/linux-2.6.29.4
# attendu : 48db0a70b306e16ce6cde153d3e5b413  out_e60/e60boot.ko
```

**2. Préparer le script `customrun_k6c.sh`.** Il désarme le watchdog du second noyau, qui sinon
redémarre la liseuse au bout de 30 s, puis note la preuve et lance telnet :

```sh
#!/bin/sh
echo V > /dev/watchdog
{ date; cat /proc/uptime /proc/cmdline; } > /home/Custom/0_k6c.txt 2>&1
setsid nohup /bin/sh /home/Custom/telnet.sh < /dev/null > /dev/null 2>&1 &
exit 0
```

**3. Copier** `e60boot.ko` et ce script dans `/home/E60/k6/`, puis ouvrir une console telnet
([telnet.md](telnet.md)). Les commandes suivantes se lancent sur la liseuse. Vérifier le module :

```sh
md5sum /home/E60/k6/e60boot.ko
```

**4. Lire le noyau d'origine** (lecture seule, sans son en-tête de 64 octets) :

```sh
dd if=/dev/mmcblk0p6 of=/tmp/zImage bs=4 skip=16 count=423191
md5sum /tmp/zImage      # attendu : eac95e7c77e0edea09e560b2b4832796
```

**5. Charger et contrôler, sans saut :**

```sh
insmod /home/E60/k6/e60boot.ko expect_kernel_restart=0xc0051124 expect_mach=1826
cat /tmp/zImage > /proc/e60boot/kernel
cat /proc/cmdline > /proc/e60boot/cmdline
echo clear > /proc/e60boot/breadcrumb
echo 666000 > /sys/devices/system/cpu/cpu0/cpufreq/scaling_setspeed
echo check > /proc/e60boot/go
cat /proc/e60boot/status
```

Attendu : crc32 `308aedef`, verdict `PRET`, ligne de commande transmise terminée par
`s3c2410_wdt.tmr_atboot=1 s3c2410_wdt.tmr_margin=30`, et coupure de la FIFO de l'UART : `oui`.

**6. Recommandé : d'abord le saut de test** (K6b), sans noyau. Garder le `customrun.sh` habituel
pour retrouver telnet ensuite, et utiliser la commande de l'étape 8 avec la chaîne
`JE-CONFIRME-TEST-LED`. Attendu : 1, 2 puis 3 éclairs, voyant fixe, 5 éclairs, voyant fixe, puis
redémarrage seul environ 30 s après le saut. Ensuite :

```sh
devmem 0xE0108418       # attendu : 0xE60B018E
devmem 0xE0108300       # attendu : 0x00000004
```

Reprendre alors aux étapes 4 et 5 : le redémarrage a vidé la mémoire.

**7. Poser le script** à la place du `customrun.sh` habituel (il ne s'exécute qu'une fois) :

```sh
cp /home/E60/k6/customrun_k6c.sh /home/Custom/customrun.sh
sync
```

**8. Le saut.** MainApp est arrêté d'abord ; la session telnet est perdue :

```sh
kill $(pidof MainApp); killall esd; sleep 5
echo 666000 > /sys/devices/system/cpu/cpu0/cpufreq/scaling_setspeed
sync; sync; sleep 2
printf 'JE-CONFIRME-BOOT-E60' > /proc/e60boot/go
```

| Observation | Sens |
|---|---|
| 1, 2, 3 éclairs, voyant fixe, puis logo Samsung | le second noyau démarre |
| logo, puis redémarrage vers 30 s | `customrun.sh` n'a pas désarmé le watchdog |
| redémarrage seul, écran inchangé | blocage rattrapé par le watchdog ; lire les témoins |
| rien après 90 s | blocage non couvert par le watchdog : **retirer la batterie** |

**9. Vérifier**, dans le second noyau :

```sh
cat /proc/cmdline       # doit contenir s3c2410_wdt.tmr_atboot=1
devmem 0xE0108418       # attendu : 0xE60B0170
```

Pour revenir au noyau d'origine : redémarrage complet (appui long).

## Licence

Les fichiers de `src/noyau/` (modules, outils de test, correctif du noyau vanilla) sont sous
**GPL-2.0** seulement, comme le noyau Linux : voir
[LICENSE.GPL-2.0](../src/noyau/LICENSE.GPL-2.0). Ce sont des œuvres séparées du reste du dépôt,
qui est sous AGPL-3.0.
