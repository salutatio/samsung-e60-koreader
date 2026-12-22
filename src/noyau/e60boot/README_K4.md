# K4 : e60boot.ko, un « second boot » (façon kexec) pour le Samsung E60

> **ATTENTION, EXPÉRIMENTAL : le saut réel ne fonctionne pas sur la liseuse.** L'unique
> essai (K5b) a **figé l'appareil** ; il a fallu retirer la batterie. Cause inconnue.
> Lire [docs/noyau.md](../../../docs/noyau.md) avant toute utilisation.

État (version 0.3) : **K4a** terminé (module écrit et compilé pour le noyau E60) ; **K4b** réussi
(QEMU : 3 essais sur 3, chacun avec 4 sauts enchaînés) ; **K5a** réussi sur la liseuse (chargement,
statut et `check`, sans saut) ; **K5b échoué** (saut réel).

**Défaut connu de la v0.3** : l'écriture dans `cmdline` et `go` renvoie le nombre d'octets *après*
retrait du retour à la ligne. Le shell croit l'écriture incomplète et réécrit le `\n` seul, ce qui
efface la cmdline (ou fait afficher « chaine de confirmation incorrecte » après un `check`).
Contournement : écrire **sans retour à la ligne**, avec `printf '%s'` et non `echo`.

Aucun binaire n'est fourni : les fichiers `.ko`, `zImage`, `init` et `initrd.cpio` cités ici sont à
construire soi-même. Ce document est la note de conception rédigée avant les essais sur la
liseuse, mise à jour pour l'état ci-dessus et les commandes.

## 1. Choix de conception et licence

* **2ndboot-ng** (XVilka) est sous **GPL v3** (fichier LICENSE). Son module affiche pourtant `MODULE_LICENSE("GPL")`.
  Un module qui se lie aux symboles d'un noyau GPL v2 seulement ne peut pas contenir de code GPL v3. Ce projet vise en plus l'OMAP3430 et repose sur son propre chargeur.
  **Je n'en ai rien repris.** e60boot est écrit de zéro, sous **GPL v2**, ce qui lui donne accès aux symboles EXPORT_SYMBOL_GPL.
* Les références (toutes en GPL v2) sont : `arm_machine_restart()` et `setup_mm_for_reboot()` de 2.6.29, `v7_flush_dcache_all` (cache-v7.S), `cpu_v7_reset`, et le principe de la liste d'indirection de kexec ARM (`relocate_kernel.S`, noyaux 2.6.30 et suivants).
* **Aucune adresse lue dans /proc/kallsyms n'est nécessaire.** Tout ce qui sert est exporté ou en ligne (inline) :
  * le vidage du cache passe par `flush_cache_all()`, qui appelle `cpu_cache.flush_kern_all`. Le noyau Samsung force `MULTI_CACHE`, donc `cpu_cache` est exporté (et `__cpuc_flush_kern_all` sur le noyau vanilla) ;
  * l'invalidation du TLB et `flush_pmd_entry` sont en ligne (asm/tlbflush.h) ;
  * je refais moi-même le mapping 1:1 de `setup_mm_for_reboot` (non exporté). Une seule section de 2 Mo suffit ;
  * l'arrêt propre des périphériques se fait en détournant `arm_pm_restart` (exporté GPL), puis en appelant `kernel_restart(NULL)` (exporté GPL). Ce dernier enchaîne les notificateurs de reboot, `device_shutdown()` et `sysdev_shutdown()`, puis `machine_restart()`, qui appelle notre crochet.
    Rappel : sur l'E60, `arch_reset()` est vide (mach-s5pc100/include/mach/system.h) et aucun code Samsung ne remplace `arm_pm_restart`.

### Déroulement du saut
1. Le zImage et l'initrd facultatif sont copiés dans des **pages éparses** (alloc_page). Aucune page source ne doit tomber dans une zone de destination :
   la page des ATAG, `[load_addr, +8 Mo)` et `[initrd_addr, +16 Mo)`. Une page qui y tombe est mise de côté puis rendue plus tard.
   Ce cas se produira sur l'E60, où la mémoire `__init` libérée se trouve juste après 0x20008000. QEMU l'a vérifié : 3246 pages rejetées, puis un démarrage réussi.
2. Préparation, faite dans le contexte du processus qui écrit dans `go`, et qui peut échouer proprement :
   * une page d'ATAG : CORE, MEM, INITRD2 si besoin, REVISION et SERIAL recopiés du noyau courant, CMDLINE, NONE ;
   * une liste chaînée de pages `(dst|1, src)`, avec `(2, page suivante)` et `(4, fin)` ;
   * une page de trampoline (320 octets, code indépendant de la position, sans pile).
3. Si `use_shutdown=1` (défaut) : `arm_pm_restart = crochet`, puis `kernel_restart(NULL)`, ce qui exécute `device_shutdown()`. Le watchdog s3c2410 est alors arrêté par son `.shutdown`.
   Si `use_shutdown=0` : saut direct, et le module coupe lui-même WTCON (adresse 0xEA200000).
4. Crochet : IRQ et FIQ masquées. Section 1:1 (VA = PA, non cachée, comme setup_mm_for_reboot) sur le trampoline, `flush_cache_all()`, `local_flush_tlb_all()`, puis appel du trampoline à son adresse physique.
5. Trampoline :
   * nettoyage et invalidation du D-cache par set/way jusqu'au LoC, ce qui inclut le **L2 intégré du Cortex-A8** ;
   * coupure de la MMU, du D-cache, de l'I-cache et de la prédiction de branchement ;
   * second nettoyage par set/way, puis ICIALLU, BPIALL et TLBIALL ;
   * copie des pages selon la liste, ICIALLU ;
   * saut à `load_addr` avec `r0=0`, `r1=mach_type`, `r2=atag_addr`.
   Le zImage se décompresse et se déplace lui-même si besoin. C'est le cas sur l'E60 : chargé à 0x20008000, il chevauche sa propre cible de décompression. QEMU a exercé exactement ce cas (0x70008000).

## 2. Paramètres (défauts = E60)

| paramètre | défaut E60 | QEMU (realview-pb-a8) | rôle |
|---|---|---|---|
| mach_type | 1826 | 1897 | passé dans r1 |
| ram_base / ram_size | 0x20000000 / 0x10000000 | 0x70000000 / 0x08000000 | ATAG_MEM |
| load_addr | 0x20008000 | 0x70008000 | emplacement du zImage et point d'entrée (= load/entry de l'en-tête uImage Samsung) |
| atag_addr | 0x20000100 | 0x70000100 | passé dans r2 |
| initrd_addr | 0x21000000 | 0x71000000 / 0x77000000 | ATAG_INITRD2 (seulement si un initrd est chargé) |
| use_shutdown | 1 | 1 et 0 en alternance | 1 = kernel_restart/device_shutdown ; 0 = saut direct |
| pass_rev_serial | 1 | 1 | recopie system_rev et system_serial |
| wdt_phys | 0xEA200000 | 0 | WTCON : lu dans status ; coupé en saut direct |
| expect_kernel_restart | 0 | – | si non nul : refuse de se charger si &kernel_restart diffère (E60 : **0xc0051124**) |
| expect_mach | 0 | – | si non nul : refuse de se charger si `__machine_arch_type` diffère (E60 : 1826) |

## 3. Interface /proc/e60boot/

| fichier | droits | usage |
|---|---|---|
| kernel | w | `cat zImage > kernel` (chaque ouverture remplace l'image ; écriture séquentielle, 8 Mo au plus) |
| initrd | w | facultatif, 16 Mo au plus |
| cmdline | rw | `printf '%s' "..." > cmdline` (pas `echo`, voir le défaut connu) |
| status | r | **essai à blanc** : tailles, crc32 (identique à `zlib.crc32`), en-tête zImage, plage physique des pages, cmdline, adresses, WTCON, cible de `arm_pm_restart`, `&kernel_restart`, verdict PRÊT ou REFUSÉ. Ne saute jamais. |
| go | w | `check` : prépare tout (liste, ATAG, trampoline), le journalise dans dmesg et status, puis libère tout. **Aucun saut.**<br>`JE-CONFIRME-BOOT-E60` : saut réel. Toute autre chaîne donne EPERM. |

### Sécurités
* L'image est refusée sans le magique 0x016f2818 à l'offset 0x24. Elle est aussi refusée si elle est tronquée (taille reçue inférieure à fin − début de l'en-tête), si elle fait plus de 8 Mo, si la cmdline est vide, ou si les adresses sont hors RAM, mal alignées ou se chevauchent.
* Un uImage brut (comme kernel.bin) est **refusé**. Il faut retirer l'en-tête de 64 octets.
* `go` exige la chaîne exacte. Il refuse aussi de partir pendant un envoi en cours.
* `rmmod` libère tout tant qu'aucun saut n'a eu lieu (testé dans QEMU).
* **Aucune écriture sur un périphérique bloc**, nulle part dans le code. Le module n'écrit qu'en RAM, et dans WTCON seulement en saut direct.

## 4. Construction et vérifications (K4a)

`make e60` produit `out_e60/e60boot.ko` (sans symboles de débogage) et `e60boot.debug.ko`. `make qemu` fait de même dans `out_qemu/`.
Les options de compilation sont celles de K3 (`-std=gnu89 -fno-pic -fno-pie -mno-unaligned-access -fno-stack-protector`) avec gcc 13.3 arm-linux-gnueabi.

* **out_e60/e60boot.ko : md5 `6324174624557487095fac784d799397`** (20 860 octets)
* vermagic : `2.6.29.4 mod_unload ARMv7 ` (identique), licence GPL, version 0.3
* `.gnu.linkonce.this_module` = **0x108**, comme K3 et les modules d'origine
* Relocations : uniquement R_ARM_ABS32 et R_ARM_CALL, que le chargeur 2.6.29 accepte. Le trampoline n'a aucune relocation.
* **Les 42 symboles indéfinis sont tous présents dans le Module.symvers de référence** :
  `__alloc_pages_internal __arm_ioremap __copy_from_user __free_pages __iounmap __machine_arch_type __memzero arm_pm_restart* contig_page_data cpu_cache crc32_le init_mm kernel_restart* mem_map memcpy mutex_lock mutex_unlock param_get_int/uint/ulong param_set_int/uint/ulong printk proc_create_data proc_mkdir remove_proc_entry seq_lseek seq_printf seq_read single_open single_release snprintf sprint_symbol* strcmp strcpy strlen system_rev system_serial_high system_serial_low vfree vmalloc`
  (* = EXPORT_SYMBOL_GPL)
* **Aucun symbole non exporté n'est utilisé**, donc aucune adresse kallsyms n'est à passer. `expect_kernel_restart=0xc0051124` sert seulement de verrou de vérification : le module refuse de se charger si le noyau n'est pas celui attendu.

## 5. Validation dans QEMU (K4b)

* **Machine** : `qemu-system-arm 8.2.2 -M realview-pb-a8 -m 128` (Cortex-A8).
* **Noyau** : vanilla 2.6.29.4 (`realview_defconfig` avec MACH_REALVIEW_PBA8, CPU_V7, REALVIEW_HIGH_PHYS_OFFSET pour une RAM à 0x70000000, et BLK_DEV_INITRD). La config est dans `tests/realview_pba8_2.6.29.4.config`.
  Correctifs nécessaires pour gcc 13 et binutils 2.42 (`tests/gcc13_vanilla_2.6.29.4.patch`) :
  * compiler-gcc13.h ;
  * `#alloc,#execinstr` remplacé par `"ax"` dans les .S ;
  * `__asmeq` neutralisé ;
  * `defined(@x)` corrigé dans timeconst.pl ;
  * à la compilation : `LDFLAGS_BUILD_ID=` (sinon la note build-id décale l'Image de 0x40 octets), et KCFLAGS sans `-fno-pic` pour que le décompresseur reste PIC.
  Ces correctifs ne touchent pas l'arbre Samsung.
* **Pas de busybox** : la glibc statique moderne refuse les noyaux antérieurs à 3.2. `tests/init.c` est un /init sans libc qui appelle directement le noyau. Pour chaque génération N, il :
  * fait insmod, charge `/zImage`, reconstruit un initrd cpio (init + ko + zImage), écrit la cmdline `e60gen=N+1` ;
  * lit status, lance `check`, vérifie qu'une mauvaise chaîne est refusée, puis lance GO ;
  * en génération 1 seulement, vérifie d'abord les refus : image qui n'est pas un zImage, zImage tronqué, cmdline vide, GO sans cmdline, puis rmmod et nouvel insmod avec une image chargée ;
  * alterne use_shutdown=1 et 0. La génération 2 utilise initrd_addr=0x77000000 pour forcer le rejet de pages : 3246 rejetées, puis un démarrage réussi.
* **Résultat** : `tests/run_test.sh 3` donne

```
essai 1 : PASS (5 s, 5 demarrages du noyau, 4 sauts e60boot)
essai 2 : PASS (5 s, 5 demarrages du noyau, 4 sauts e60boot)
essai 3 : PASS (5 s, 5 demarrages du noyau, 4 sauts e60boot)
```

Extrait du journal série d'un essai :
```
[    0.732459] Restarting system.
[    0.732679] e60boot: saut vers le second noyau (entree 70008000, machine 1897, ATAG 70000100)
Uncompressing Linux........................... done, booting the kernel.
[    0.000000] Linux version 2.6.29.4 (gcc version 13.3.0 ...) #6 ...
==== E60TEST: generation 2 : /init demarre ====
E60TEST: /proc/cmdline = console=ttyAMA0 mem=128M rdinit=/init e60gen=2
E60TEST: /proc/uptime  = 0.50 0.00
...
E60TEST: PASS - 4 sauts e60boot reussis, generation 5 atteinte
```
`/proc/uptime` repart de zéro à chaque génération. Les horodatages de printk, eux, ne repartent pas : `sched_clock` lit un compteur matériel que personne ne remet à zéro, puisqu'il n'y a pas de reset matériel. C'est attendu.
Le crc32 du zImage relu par le module (b8a1fd91) est identique au `zlib.crc32` calculé sur l'hôte.

Limite : dans QEMU, les opérations de cache et le L2 sont des no-op, et il n'y a ni EPD, ni MMC, ni wifi. Le test valide la logique (liste, ATAG, MMU, relocation, chemin device_shutdown), pas le comportement des caches ni des périphériques de l'E60.

## 6. Utilisation sur l'E60

Préparer le zImage sur le PC. `kernel.bin` est un uImage dont load = entry = 0x20008000 :
```
dd if=kernel.bin of=zImage bs=64 skip=1      # 1 692 764 octets, crc32 308aedef
python3 -c "import zlib;print('%08x'%zlib.crc32(open('zImage','rb').read()))"
```

**K5a, aucun saut (validé sur la liseuse) :**
```
insmod /tmp/e60boot.ko expect_kernel_restart=0xc0051124 expect_mach=1826
cat /tmp/zImage > /proc/e60boot/kernel
printf '%s' "root=/dev/mmcblk0p1 rootfstype=squashfs init=/linuxrc console=ttySAC0,115200 mem=256M" > /proc/e60boot/cmdline
cat /proc/e60boot/status          # crc32 attendu 308aedef, verdict PRET
printf '%s' check > /proc/e60boot/go   # prepare puis libere, aucun saut
cat /proc/e60boot/status; dmesg | tail -5
rmmod e60boot
```
Points à vérifier dans status :
* `arm_pm_restart -> arm_machine_restart+0x0/...` ;
* `&kernel_restart = c0051124` ;
* la valeur de WTCON (bit 5 = watchdog actif) ;
* le nombre de pages rejetées ;
* la plage physique des pages sources : en dehors de 0x20000000-0x20808000 et de 0x21000000-0x22000000.

**K5b, saut réel : NE PAS LANCER, il fige la liseuse** (essai du 22/12, voir
[docs/noyau.md](../../../docs/noyau.md)). Il se déclenche en écrivant la chaîne de confirmation dans
`/proc/e60boot/go`. Si l'appareil se fige, il faut retirer la batterie.

## 7. Commandes à lancer sur l'appareil (lecture seule)

```
grep -E " (kernel_restart|arm_pm_restart|arm_machine_restart|machine_restart|kernel_restart_prepare|device_shutdown|cpu_cache|v7_flush_kern_cache_all|cpu_v7_reset|cpu_v7_proc_fin|setup_mm_for_reboot|__machine_arch_type|system_rev)$" /proc/kallsyms
cat /proc/iomem
cat /proc/cpuinfo
cat /proc/cmdline
cat /proc/modules
cat /proc/misc; ls -l /dev/watchdog* 2>/dev/null
cat /proc/interrupts
cat /proc/mounts
dmesg | grep -i -E "wdt|watchdog|epd|mmc|sdhci|sdio|wlan|wifi|ar6|usb"
```
Seule l'adresse de `kernel_restart` (déjà connue : c0051124) sert, comme valeur de `expect_kernel_restart`. Les autres permettent de recouper :
* `cpu_cache`, puisque MULTI_CACHE est attendu ;
* `/proc/iomem`, pour la RAM 20000000-2fffffff et la position de Kernel text/data par rapport aux zones de destination ;
* la présence de `/dev/watchdog` et de son IRQ, pour savoir si le watchdog tourne.

## 8. Risques propres à l'E60

* **Contrôleur EPD (Epson Broadsheet sur s3c_epd)** : le pilote n'a pas de `.shutdown`. Le contrôleur reste dans son état courant, et le second noyau refera sa probe. L'image reste affichée (encre bistable).
  Il ne faut pas sauter pendant un rafraîchissement. Les écritures dans la flash SPI du Broadsheet (forme d'onde) ne passent que par ioctl, pas par la probe.
* **Wifi (SDIO)** : en général pas de `.shutdown`. La puce reste alimentée et dans un état inconnu, et le second noyau risque d'échouer à l'initialiser. Couper le wifi avant le saut (ifconfig down, rmmod).
* **MMC (sdhci/hsmmc)** : il faut faire `sync` et démonter, ou remonter en lecture seule, les partitions inscriptibles. La racine squashfs est en lecture seule. Une requête MMC en vol pendant le saut pourrait corrompre une partition RFS ou FAT.
  Le module lui-même n'écrit jamais sur un périphérique bloc.
* **Watchdog** : il est arrêté par `device_shutdown` (mode par défaut) ou par le module (mode direct).
  S'il était actif et que le second noyau ne le relance pas, il n'y a pas de problème. Mais si l'arrêt échouait, l'appareil redémarrerait dans le firmware d'origine, ce qui est un échec sans danger. status affiche WTCON.
* **L2 du Cortex-A8** : il est nettoyé et invalidé par set/way avant et après la coupure du cache. Le bit L2EN (registre de contrôle auxiliaire) est conservé, comme le laisse le chargeur d'amorçage.
  C'est le point que QEMU ne peut pas valider (caches émulés comme no-op).
* **État laissé par le chargeur d'amorçage** (horloges, PLL, domaines d'alimentation, PMIC) : le second noyau trouve l'état du premier, pas celui du chargeur d'amorçage. Les blocs mis en veille par la gestion d'énergie du premier noyau (LCD, USB OTG, audio) pourraient ne pas être réveillés.
  Le noyau Samsung n'analyse aucun ATAG propre à Samsung (aucun `__tagtable` hors setup.c). En revanche, on ne connaît pas les ATAG d'origine, faute de /proc/atags.
* **USB gadget / OTG** : la connexion USB tombe au moment du saut.
* **Pas de retour possible** : après `go`, en cas de blocage, il faut un reset matériel (retrait de la batterie lors de l'essai K5b).

## 9. Fichiers

* `src/e60boot.c`, `src/e60boot_tramp.S`, `src/Kbuild`, `Makefile`
* `tests/init.c`, `mkcpio.py`, `run_test.sh`, `realview_pba8_2.6.29.4.config`,
  `gcc13_vanilla_2.6.29.4.patch`, `RESUME.txt` (résultat des 3 essais)

Produits de construction, non fournis :

* `out_e60/e60boot.ko` (md5 6324174624557487095fac784d799397)
* `out_qemu/e60boot.ko` (md5 33c5e38ba381cd885eef5d18d96f59fb)

Refaire le test QEMU (arbres noyau préparés comme dans [docs/noyau.md](../../../docs/noyau.md)) :

```sh
make qemu QEMU_KDIR=/chemin/vers/qemu_kbuild
cd tests
arm-linux-gnueabi-gcc -march=armv7-a -marm -mfloat-abi=soft -O2 -ffreestanding -fno-builtin \
    -fno-stack-protector -fno-pic -fno-pie -nostdlib -static -no-pie -Wl,--build-id=none -s \
    -o init init.c
ZIMAGE=/chemin/vers/zImage ./run_test.sh 3
```
