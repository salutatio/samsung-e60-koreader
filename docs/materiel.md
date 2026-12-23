# Matériel et système de la Samsung E60

*English version: [en/materiel.md](en/materiel.md)*

Faits relevés sur l'appareil (console telnet, mode de secours, USB) ou lus dans les sources
GPL de Samsung. Les points déduits sont signalés comme tels.

## Matériel

| Élément | Valeur |
|---|---|
| Modèle | Samsung E60, carte `SNE-60K` (2010) |
| Processeur | Samsung S5PC100, ARM Cortex-A8 (ARMv7, **vfp** et **neon**) |
| Mémoire vive | 256 Mo (≈ 130 Mo libres pendant KOReader) |
| Écran | e-ink 6", 600x800, 4 bits/pixel (16 valeurs, mais 8 gris montrés, voir [ecran.md](ecran.md#gris--16-niveaux-acceptés-8-montrés)), `/dev/fb0`, pilote `s3c_epd` |
| Boutons | `/dev/input/event0`, `s3c-keypad` (evdev standard) |
| Stylet | numériseur Hanwang sur `/dev/ttySAC2` + `/dev/input/s5p_tsp` (char 215,1) |
| Wi-Fi | module Murata (Broadcom, pilote `dhd`), interface `eth0` |
| Audio / alimentation | WM8960 / MAX8698 |
| USB | Samsung `04E8:2053`, « File-backed Storage Gadget » (vu comme disque) ; détection du branchement : [usb.md](usb.md) |
| Horloge | RTC matérielle (`/proc/driver/rtc`, `hwclock`) |
| Voyant bleu | GPJ1(0), aussi commandé par `/proc/power_led` |

### Registres utiles à l'exploration du noyau

Lus sur la liseuse avec `devmem` (voir [noyau.md](noyau.md)) :

| Registre | Adresse | Relevé |
|---|---|---|
| UFCON de l'UART0 | 0xEC000008 | `0x51` : FIFO active (bit 0) sous le noyau Samsung |
| INFORM6 / INFORM7 | 0xE0108418 / 0xE010841C | non utilisés par le noyau Samsung ; INFORM6 vérifié conservé après un reset logiciel, les deux relus après un reset watchdog |
| RST_STAT | 0xE0108300 | 4 après un reset watchdog, 8 après un reset logiciel (8 aussi relevé avant celui-ci : cette valeur ne lui est pas propre) |
| GPJ1DAT | 0xE0300224 | bit 0 = voyant bleu (1 = allumé) |

## Logiciel

| Élément | Valeur |
|---|---|
| Noyau | Linux **2.6.29.4**, compilé par Samsung (gcc 4.2.2), **EABI seul** (`CONFIG_AEABI=y`, pas d'OABI) |
| Bibliothèque C | glibc **2.6.1** (`ld-2.6.1.so`) |
| Shell | BusyBox 1.14 (`ash`) : `sleep` en secondes entières, pas de `tail -f` sûr en telnet |
| Interface Samsung | `MainApp -qws` (Qt Embedded 4.5.1), dans `/usr/local/Trolltech/QtEmbedded-4.5.1-arm/bin`, lancé par `/etc/init.d/rcS`, **non relancé automatiquement** s'il s'arrête |
| Chien de garde (watchdog) | présent mais non utilisé par Samsung (arrêter MainApp ne redémarre pas la liseuse) ; `e60boot` s'en sert, 32 s au plus |
| Firmware | 1002.0 avec la modification « bohwaz » (exécute `/home/Custom/customrun.sh` une fois, `permarun.sh` à chaque démarrage) |

## Partitions et montages

- Système principal : squashfs en lecture seule (`/dev/mmcblk0p1`).
- `/home` : partition RFS (`/dev/mmcblk0p2`), **c'est le disque vu en USB** ; on peut y
  exécuter des programmes. Système de fichiers de type FAT : **pas de liens symboliques**
  (le paquet KOReader `kindle-legacy` n'en contient pas).
- `/root` : partition RFS (`/dev/mmcblk0p3`) ; contient notamment `touch_type.conf`.
- `/dev/mmcblk0p6` : noyau normal (lecture seule) ; `/dev/mmcblk0p7` : noyau de **secours**,
  **ne jamais y toucher**.
- `/tmp` : tmpfs de 64 Mo.
- Carte microSD : `/mnt/sd` (vfat).

## Pourquoi KOReader `kindle-legacy`

Le paquet `kindle-legacy` (Kindle 2/3/DX) est construit avec au plus des symboles
GLIBC_2.5 (vérification `bincheck` dans l'intégration continue de KOReader). La glibc
2.6.1 de l'E60 le satisfait, et le Cortex-A8 exécute le code ARMv6/EABI : **aucune
recompilation de KOReader n'a été nécessaire**, seul du Lua a été ajouté.

## Pourquoi on garde le noyau d'origine

Étude faite au début du projet : le S5PC100 a quitté Linux mainline après 3.16 et la
carte E60 n'y a jamais été intégrée ; plusieurs pièces (Wi-Fi, système de fichiers RFS)
ne sont fournies qu'en binaire. Un noyau récent demanderait un portage lourd et, pour le
tester sans risque, l'accès à la console série (soudure). **Hors du périmètre** de ce
projet « sans soudure ».

Une exploration limitée et expérimentale (démarrer un second noyau depuis la mémoire vive, sans
flasher) est décrite dans [noyau.md](noyau.md) ; le noyau d'origine a pu être relancé ainsi une
fois.
