# e60boot v0.5 : un « second boot » (façon kexec) pour le Samsung E60

> **EXPÉRIMENTAL, à vos risques.** La v0.5 a démarré un second noyau depuis la RAM **deux
> fois sur deux** (K6c, 22 décembre 2026), ce qui reste un petit échantillon. Auparavant, la v0.3 avait
> **figé la liseuse** (retrait de la batterie nécessaire). Un blocage reste possible.
> Lire [docs/noyau.md](../../../docs/noyau.md) avant toute utilisation : la procédure complète
> s'y trouve.
>
> Le module n'écrit sur **aucun périphérique bloc** : rien n'est flashé. `/dev/mmcblk0p7` est le
> **noyau de secours : ne jamais y toucher**.

Aucun binaire n'est fourni : les fichiers `.ko`, `zImage`, `kernel.bin`, `init` et `initrd.cpio`
cités ici sont à construire ou à extraire soi-même. Les chemins de sources du noyau
(`drivers/...`, `arch/...`) sont relatifs à l'arbre 2.6.29.4 de Samsung.

## 1. État des essais

| Version | Essai | Résultat |
|---|---|---|
| v0.3 | QEMU, puis chargement et `check` sur la liseuse (K5a) | réussi |
| v0.3 | saut vers un noyau (K5b) | **liseuse figée**, retrait de la batterie |
| v0.4 | saut vers la charge de test (K6b) | saut et reset automatique par watchdog réussis ; préparation de l'écran en échec (code 3) |
| v0.5 | saut vers la charge de test (K6b) | réussi, écran compris (code 1) |
| v0.5 | saut vers un noyau (K6c) | **second noyau démarré**, jusqu'à l'interface Samsung ; 2 essais réussis sur 2 |

Relevés après K6b :

| Registre | v0.4 | v0.5 |
|---|---|---|
| INFORM6 | `E60B038E` : charge allée au bout, écran en échec | `E60B018E` : charge allée au bout, écran OK |
| INFORM7 | `04030000` | `14033014` : RUN avant, RUN après, attente HRDY de 20 ms |
| RST_STAT | `00000004` (watchdog) | `00000004` (watchdog) |

L'attente de 20 ms montre que le délai de 10 ms de la v0.4 était trop court.

Après K6c, dans le second noyau : INFORM6 = `E60B0170` (écran OK, saut vers le noyau effectué).

## 2. Le blocage de la v0.3 : FIFO de l'UART0

- `arch/arm/plat-s3c/include/plat/uncompress.h` : si la FIFO de l'UART est active (UFCON
  bit 0 = 1), le `putc()` du décompresseur attend `level < fifo_max`. Or `fifo_max` n'est rempli
  que par `arch_detect_cpu()`, qui est vide pour le S5PC100
  (`mach-s5pc100/include/mach/uncompress.h`). La comparaison est donc `0 < 0` : boucle sans fin
  dès le premier caractère de « Uncompressing Linux... ».
- Le premier noyau active cette FIFO (`drivers/serial/s5pc100.c`, `mach-smdkc100.c`) et rien ne
  la coupe à l'arrêt. **Lu sur la liseuse : UFCON = 0x51**, donc FIFO active.
- `hosttest/run_putc.sh` exécute la vraie fonction `putc()` du noyau d'origine sous `qemu-arm` :
  avec UFCON = 1 ou 0x51, elle ne revient jamais ; avec UFCON = 0, elle revient.
- **Correctif de la v0.5** : juste avant le saut, le module attend que l'émetteur soit vide
  (50 ms au plus), puis écrit UFCON = 0 (`uart_unfifo=1`).

La charge de test de K6b ne pouvait pas révéler ce défaut : elle a sa propre routine d'affichage,
bornée. Aucun contre-essai n'a été fait sur la liseuse avec `uart_unfifo=0`.

## 3. Conception

`e60boot` est écrit de zéro, sous **GPL v2**. Rien n'est repris de *2ndboot-ng*, qui est sous
GPL v3, donc incompatible avec un module lié à un noyau GPL v2 seulement. Références utilisées,
toutes en GPL v2 : `arm_machine_restart()` et `setup_mm_for_reboot()` de 2.6.29,
`v7_flush_dcache_all`, `cpu_v7_reset`, et le principe de la liste d'indirection de kexec ARM.

Tous les symboles utilisés sont exportés : aucune adresse de `/proc/kallsyms` n'est nécessaire.
`expect_kernel_restart=0xc0051124` sert seulement de verrou, pour refuser un autre noyau.

### Déroulement du saut

1. Le zImage et l'initrd facultatif sont copiés dans des pages éparses, hors des zones de
   destination. Une liste chaînée de pages, une page d'ATAG et le trampoline sont préparés. Cette
   partie peut échouer proprement.
2. `use_shutdown=1` (défaut) : `arm_pm_restart` est détourné, puis `kernel_restart(NULL)` exécute
   `device_shutdown()`. `use_shutdown=0` : saut direct.
3. IRQ et FIQ coupées, puis **watchdog armé** (au moins 20 s).
4. Préparation de l'écran (section 6).
5. Mise au repos (`quiesce`) : VIC, SDHCI, USB OTG.
6. FIFO de l'UART0 coupée, watchdog rechargé à `wdt_timeout`.
7. Trampoline : nettoyage des caches (L2 compris), coupure de la MMU et des caches, copie des
   pages, puis saut à `load_addr` avec `r0=0`, `r1=mach_type`, `r2=atag_addr`.

### Watchdog

- PCLK = 66 750 000 Hz, diviseur 256 × 128 : 2037 tics par seconde, soit 32 s au plus. 30 s
  correspondent à 61 110 tics.
- Le pilote Samsung **arrête** le watchdog à son initialisation si `tmr_atboot=0`, sa valeur par
  défaut. Le module ajoute donc `s3c2410_wdt.tmr_atboot=1 s3c2410_wdt.tmr_margin=30` à la ligne de
  commande du second noyau.
- Le second noyau doit ensuite désarmer le watchdog avec `echo V > /dev/watchdog`, sinon il est
  réinitialisé au bout de 30 s.
- **Limite** : d'après les sources, le second noyau coupe très tôt l'horloge du watchdog
  (`plat-s5pc1xx/clock.c`), qui ne revient qu'à l'initialisation du pilote. Un blocage entre ces
  deux moments ne provoquerait sans doute aucun reset : **il faudrait retirer la batterie**.

## 4. Interface `/proc/e60boot/`

| Fichier | Droits | Usage |
|---|---|---|
| `kernel` | w | `cat zImage > kernel` (8 Mo au plus ; chaque ouverture remplace l'image) |
| `initrd` | w | facultatif, 16 Mo au plus |
| `cmdline` | rw | ligne de commande du second noyau |
| `status` | r | état complet et verdict PRET ou REFUSE ; ne saute jamais |
| `breadcrumb` | rw | témoins décodés ; écrire `clear` pour les effacer |
| `go` | w | `check`, `check-test` : tout préparer, puis libérer, **sans saut**<br>`JE-CONFIRME-TEST-LED` : saut vers la charge de test<br>`JE-CONFIRME-BOOT-E60` : saut vers le noyau |

Toute autre chaîne écrite dans `go` est refusée.

Sécurités :

- image refusée si elle n'est pas un zImage, si elle est tronquée ou trop grande. Un uImage brut
  est refusé : il faut retirer son en-tête de 64 octets ;
- refus si la ligne de commande est vide, ou si elle atteint 1024 caractères une fois complétée
  (le noyau la tronquerait et perdrait les options du watchdog, placées à la fin) ;
- refus si ARMCLK n'est pas à 666 MHz ;
- refus si les adresses sont hors RAM, mal alignées ou se chevauchent ;
- `rmmod` libère tout tant qu'aucun saut n'a eu lieu.

Le défaut de la v0.3 (les écritures dans `cmdline` et `go` renvoyaient une longueur trop courte, et
le shell réécrivait un `\n` seul qui effaçait la ligne de commande) est corrigé depuis la v0.4.

## 5. Paramètres (défauts = E60)

| Paramètre | Défaut | Rôle |
|---|---|---|
| `mach_type` | 1826 | numéro de machine, passé dans r1 |
| `ram_base` / `ram_size` | 0x20000000 / 0x10000000 | ATAG_MEM |
| `load_addr` | 0x20008000 | emplacement du zImage et point d'entrée |
| `atag_addr` / `initrd_addr` | 0x20000100 / 0x21000000 | ATAG (passé dans r2), initrd |
| `use_shutdown` | 1 | 1 = `kernel_restart`, 0 = saut direct |
| `pass_rev_serial` | 1 | recopie `system_rev` et `system_serial` |
| `expect_kernel_restart` / `expect_mach` | 0 / 0 | verrous de chargement (E60 : 0xc0051124 / 1826) |
| `wdt_phys` | 0xEA200000 | WTCON ; 0 = ni watchdog ni base de temps |
| `wdt_rescue` / `wdt_timeout` | 1 / 30 | armer le watchdog avant le saut ; délai en secondes |
| `wdt_pclk` | 0 | PCLK en Hz (0 = calculé depuis les registres) |
| `wdt_cmdline` / `wdt_kmargin` | 1 / 30 | options du watchdog ajoutées à la ligne de commande |
| `sys_phys` / `need_clk_khz` | 0xE0100000 / 666000 | registres d'horloge ; ARMCLK exigé (0 = pas de contrôle) |
| `led_phys` / `led_con_phys` / `led_bit` | 0xE0300224 / 0xE0300220 / 0 | LED bleue GPJ1(0) |
| `blink_ms` | 150 | demi-période des éclairs |
| `crumb_phys` / `rststat_phys` | 0xE0108418 / 0xE0108300 | témoins INFORM6/7 ; RST_STAT |
| `gpio_phys` / `epd_prep` | 0xE0300000 / 1 | préparation de l'écran |
| `epd_run` | 2 | RUN_SYS : 2 toujours, 1 seulement si SYS_STAT n'indique pas RUN, 0 jamais |
| `uart_phys` / `uart_type` | 0xEC000000 / 2 | UART0 (2 = Samsung, 1 = PL011) |
| `uart_unfifo` | 1 | couper la FIFO de l'UART0 avant le saut |
| `quiesce` | 7 | masque : 1 VIC, 2 SDHCI, 4 USB OTG |
| `l2_off` | 0 | couper le L2 dans le trampoline |
| `test_end` / `test_blinks` | 0 / 5 | charge de test : 0 attendre le watchdog, 1 reset logiciel, 2 clignoter ; nombre d'éclairs |
| `rst_phys` / `rst_val` | 0xE0200000 / 0xC100 | reset logiciel |

## 6. Préparation de l'écran

Le pilote du second noyau suppose que le contrôleur d'écran (Broadsheet) est en marche, comme le
laisse le chargeur d'amorçage. Le module envoie donc RUN_SYS, vérifie le mode RUN, puis attend que
le moteur d'affichage soit libre. Un échec n'empêche pas le saut, mais il est inscrit dans le témoin.

| Attente | v0.4 | v0.5 |
|---|---|---|
| HRDY au repos, avant RUN_SYS | 200 ms | 2 s |
| HRDY pendant un cycle commencé | 200 ms | 1 s |
| HRDY après RUN_SYS | 10 ms | 4 s |
| confirmation du mode RUN | 0,5 s | 2 s |
| moteur d'affichage libre | 2 s | 2 s |
| total | non borné | 8 s |

Ces délais sont des marges choisies, pas des chiffres du fabricant.

## 7. Lire les témoins

INFORM6 et INFORM7 survivent à un reset watchdog (INFORM6 aussi à un reset logiciel, non vérifié
pour INFORM7). Ils se lisent avec
`devmem 0xE0108418` et `devmem 0xE010841C`, ou dans `/proc/e60boot/breadcrumb`.

**INFORM6** = `0xE60B0000 | code écran << 8 | étape`.

| Étape | Sens | LED |
|---|---|---|
| 10, 18, 20 | `go` accepté, avant `kernel_restart`, crochet atteint | |
| 30, 31 | IRQ coupées, watchdog armé | |
| 32, 33, 34 | envoi de RUN_SYS, attente, écran fini | |
| 38, 3A, 3C, 3F | DMA et VIC au repos, FIFO coupée, watchdog rechargé, appel du trampoline | |
| 40 | entrée du trampoline | 1 éclair |
| 50 | MMU et caches coupés | 2 éclairs |
| 60 | copie terminée | 3 éclairs |
| 70 | saut | fixe |
| 80, 81 | charge de test : début, éclairs faits | 5 éclairs |
| 8E | charge de test : attente du reset watchdog | fixe |
| 8F, 8D | charge de test : reset logiciel demandé, clignotement sans fin | |

| Code écran | Sens |
|---|---|
| 0 | préparation non faite |
| 1 | OK : RUN_SYS envoyé, RUN confirmé, moteur libre |
| 2 | GPF2CON inattendu, rien touché |
| 3 | ancien code ambigu de la v0.4 (HRDY resté bas) |
| 4 | RUN non confirmé |
| 5 | moteur d'affichage toujours occupé |
| 6 | bus en plein cycle ou RST# bas à l'entrée, rien touché |
| 7 | HRDY bas au repos, avant RUN_SYS |
| 8 | HRDY bas en plein cycle, avant RUN_SYS |
| 9 | HRDY bas juste avant RUN_SYS, commande non envoyée |
| A | HRDY bas pendant le cycle RUN_SYS |
| B | HRDY ne remonte pas après RUN_SYS |
| C | HRDY bas en plein cycle à la relecture de SYS_STAT |
| D | HRDY perdu pendant l'attente du moteur |
| E | gestion d'énergie occupée, RUN_SYS non envoyé |
| F | OK, déjà en RUN, RUN_SYS non envoyé (`epd_run` 0 ou 1) |

**INFORM7** (v0.5) :

| Bits | Contenu |
|---|---|
| 31:16 | SYS_STAT avant (0000 = non lu) |
| 15 | SYS_STAT après, bit 14 (gestion d'énergie occupée) |
| 14:13 | mode après : 01 RUN, 10 STANDBY, 11 SLEEP |
| 12 | 1 = SYS_STAT relu après |
| 11:0 | attente HRDY en ms : celle qui a échoué (codes 7 à D), sinon la plus longue |

**RST_STAT** (`devmem 0xE0108300`) : 4 relevé après un reset watchdog, 8 après un reset logiciel.

## 8. Construction et tests

```sh
make e60 E60_KDIR=/chemin/vers/linux-2.6.29.4
# attendu : 48db0a70b306e16ce6cde153d3e5b413  out_e60/e60boot.ko (46 872 octets)
```

Compilateur : gcc 13.3 `arm-linux-gnueabi`. Vermagic : `2.6.29.4 mod_unload ARMv7 `.

**Simulation sur le PC** (gcc seul) : le code écran et UART du module (`src/e60boot_hw.h`), compilé
tel quel, face à un modèle du bus.

```sh
make host
```

Résultat : 29 cas d'écran et 3 cas d'UART, aucun échec pour la v0.5. La v0.4 est rejouée ensuite
pour comparaison ; ses lignes « ECHEC » sont attendues. Le modèle traduit le pilote Samsung, pas la
documentation du contrôleur.

**`putc()` du noyau d'origine** (demande `qemu-arm` et le `kernel.bin` d'origine, non fourni) :

```sh
sh hosttest/run_putc.sh /chemin/vers/kernel.bin
```

**QEMU** (`realview-pb-a8`, noyau 2.6.29.4 vanilla, configuration et correctif dans `tests/`) :

```sh
make qemu QEMU_KDIR=/chemin/vers/qemu_kbuild
cd tests
arm-linux-gnueabi-gcc -march=armv7-a -marm -mfloat-abi=soft -O2 -ffreestanding -fno-builtin \
    -fno-stack-protector -fno-pic -fno-pie -nostdlib -static -no-pie -Wl,--build-id=none -s \
    -o init init.c
ZIMAGE=/chemin/vers/zImage ./run_test.sh 3
```

Chaque essai comprend une chaîne de 4 sauts vers un noyau et un saut vers la charge de test.
Résultat : 3 sur 3 pour les deux ([RESUME.txt](tests/RESUME.txt)). Pour compiler le noyau de test,
passer aussi `LDFLAGS_BUILD_ID=` à `make`, et des `KCFLAGS` sans `-fno-pic`.

**Non couvert par ces tests** : caches et L2, watchdog, SDHCI, USB OTG et Wi-Fi réels.

## 9. Problèmes ouverts et risques

- **Deux essais K6c seulement**, réussis tous les deux. Seul le noyau d'origine de la liseuse a été
  relancé, pas encore un noyau modifié.
- **USB** : fonctionne. Le disque n'apparaissait pas au premier essai, car notre `telnet.sh` (v3)
  occupait `/home` ; script arrêté, il est apparu. Corrigé en v4 ([telnet.md](../../../docs/telnet.md)). La mise
  au repos du contrôleur OTG avant le saut n'était pas en cause.
- **Wi-Fi** : aucun point d'accès au début dans le second noyau, puis accès rétabli. Cause inconnue.
- **Watchdog** : ne couvre probablement pas tout le démarrage du second noyau (section 3). Il n'est
  pas encore armé non plus pendant `device_shutdown` (étape 18).
- **Domaines d'alimentation, fréquence et tension** : le second noyau trouve l'état laissé par le
  premier, pas celui du chargeur d'amorçage.
- **MMC** : faire `sync` avant le saut. Une écriture en cours pourrait abîmer `/home`.
- **Pas de retour possible** après `go` : en cas de blocage sans reset, retirer la batterie.

Pistes à essayer une par une si un saut échoue : `use_shutdown=0`, `l2_off=1`, `quiesce=0`,
`epd_run=1`.

## 10. Fichiers

- `src/` : `e60boot.c`, `e60boot_hw.h` (écran et UART), `e60boot_tramp.S`, `Kbuild`
- `hosttest/` : `run.sh`, `sim.c`, `v04_epd.inc` (code écran de la v0.4, pour comparaison),
  `run_putc.sh`, `putc_zimage.c`
- `tests/` : `init.c`, `mkcpio.py`, `run_test.sh`, `realview_pba8_2.6.29.4.config`,
  `gcc13_vanilla_2.6.29.4.patch`, `RESUME.txt`
