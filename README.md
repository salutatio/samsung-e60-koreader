# KOReader on the Samsung E60 (SNE-60K, 2010) — V1.5

*Version française : [README.fr.md](README.fr.md)*

**Unofficial** port of [KOReader](https://github.com/koreader/koreader) to the Samsung E60
e-reader (model SNE-60K, 2010), **with no soldering, without opening the device and without
flashing any firmware**: everything goes through the internal memory, accessible over USB, and a
script run at startup.

> **Mandatory condition**: this project flashes nothing, but the firmware must **already** be 1002.0 with the
> community "bohwaz" modification, which runs the scripts in `/home/Custom`
> ([docs/en/telnet.md](docs/en/telnet.md)). Without it, nothing starts. It comes from the community firmware **FoxFirmware v2.1** (2011), which is not provided
> here: installing it means flashing, with a risk ([docs/en/telnet.md](docs/en/telnet.md#where-this-modification-comes-from)).
>
> **Tested on one e-reader only**, at your own risk. Project made with the help of an AI, for the code and the documentation.
>
> **To install without compiling**: [download the V1.5 package](https://github.com/salutatio/samsung-e60-koreader/raw/telechargement/e60-koreader-v1.5.zip) (zip, 0.6 MB; [checksums and sources](https://github.com/salutatio/samsung-e60-koreader/tree/telechargement)).

> **Version V1.5**: **direct display** from the Mac. One command sends an image, a PDF or a text file to the
> e-reader over SSH, and the buttons turn the pages ([docs/en/affichage.md](docs/en/affichage.md)). Optional. The other
> programs are those of V1.4.
>
> **Version V1.4.1**: English documentation.
>
> **Language**: the scripts, the boot menu and the messages shown on the device are **in French**.
> The English documentation quotes them as they appear and gives their meaning.
>
> **Version V1.4**: **key-based SSH** access replaces the passwordless telnet console
> ([docs/en/ssh.md](docs/en/ssh.md)). Optional: KOReader and Notes do not need it.
>
> At startup, a menu offers **KOReader** (Next button), the
> **Samsung interface** (Prev button, or automatically after 10 s) or
> **Notes** (Enter button): writing and drawing with the stylus, pages saved on the e-reader,
> then converted to text, Word and PDF on a Mac, offline ([docs/en/notes.md](docs/en/notes.md)).
> Telnet is no longer needed. Exiting KOReader or Notes returns to the Samsung interface.
>
> **Experimental**: a **second kernel** has been started from RAM, without flashing
> anything ([docs/en/noyau.md](docs/en/noyau.md)). Succeeded 2 times out of 2 to date; not needed for KOReader.

<p align="center">
<img src="docs/photos/menu_trois_choix.jpg" alt="Boot menu with three choices, photo of the screen" width="320">
<img src="docs/photos/lancement_koreader.jpg" alt="KOReader starting from the menu" width="320">
</p>

## Goal

Give a second life to a 2010 e-reader (Linux 2.6.29.4, 256 MB of RAM, 600x800 e-ink screen with
8 gray levels, Hanwang stylus) by running a modern reader on it, while keeping the original
Samsung software ("MainApp") intact.

## Status (V1.5)

| Feature | Status |
|---|---|
| **Boot menu "KOReader, Samsung or Notes"**, without telnet ([docs/en/menu.md](docs/en/menu.md)) | ✅ permanent; KOReader, Notes and Prev validated with this menu, timeout validated with the previous one |
| **Notes**: writing, sizes, on-screen eraser, undo, pages ([docs/en/notes.md](docs/en/notes.md)) | ✅; including the eraser end of the stylus and very fast writing |
| Conversion of notes to txt, docx and pdf on a Mac, offline ([docs/en/notes.md](docs/en/notes.md#conversion-on-a-mac)) | ✅ on one Mac; text to be proofread (7.7% errors on a single 78-character page) |
| **Direct display** of images, PDFs and text files from the Mac, over SSH ([docs/en/affichage.md](docs/en/affichage.md)) | ✅ on the e-reader; error cases only seen in a virtual machine |
| Screen (`s3c_epd` driver, full and partial refreshes) | ✅; 8 grays shown out of 16 accepted ([docs/en/ecran.md](docs/en/ecran.md#grays-16-levels-accepted-8-shown)) |
| Buttons (D-pad, OK, Back, Menu, Home, pages, volume) | ✅ |
| Stylus in KOReader (tap, swipe, long press) through `tsp2ev` | ✅ |
| Exit KOReader → back to the Samsung interface | ✅ |
| System date and time (RTC clock corrected) | ✅ |
| Key-based, passwordless **SSH**: commands, console, `scp -O` ([docs/en/ssh.md](docs/en/ssh.md)) | ✅; port closed automatically (verified with a duration of 5 min) |
| Telnet removed from startup, can be brought back over USB ([docs/en/ssh.md](docs/en/ssh.md#if-ssh-no-longer-responds-two-fallbacks-over-usb)) | ✅ |
| Starting a second kernel, **experimental** ([docs/en/noyau.md](docs/en/noyau.md)) | 🧪 2 successful starts out of 2 with `e60boot` v0.5 |

**Known limitations of V1.5**

- The menu appears about ten seconds **after** the Samsung home screen (it waits
  for the Samsung interface to be in a safe state before stopping it), i.e. about 12 s.
- The menu only appears after a **complete power-off** (long press), not when waking from
  simple sleep (short press).
- **Wi-Fi is turned off** during KOReader and Notes (needed to free the stylus, see
  [docs/en/stylet.md](docs/en/stylet.md)); it must be turned back on in the Samsung interface afterwards.
- No sleep (the power button is neutralized in KOReader), no
  battery indication.
- The stylus eraser is not used in KOReader.
- Notes: the screen follows the writing with a slight delay, and recognition on the Mac varies from
  one reading to the next ([docs/en/notes.md](docs/en/notes.md#recognition-quality)).
- SSH: full root access as soon as the key is accepted; no SFTP (`scp -O` mandatory);
  unreachable when Wi-Fi is off, including through the automatic settings of the Samsung interface.
- Direct display: quitting turns off Wi-Fi and SSH, to be turned back on before the next transfer; still images, 60 pages
  at most; command for Mac only ([docs/en/affichage.md](docs/en/affichage.md#limits)).
- USB: the disk does not appear at every connection ([docs/en/usb.md](docs/en/usb.md)).

**Open, unexplained problems** (seen once each, details in
[docs/en/menu.md](docs/en/menu.md#open-unexplained-problems) and
[docs/en/usb.md](docs/en/usb.md#what-remains-uncertain))

- One startup stayed stuck on the full Samsung progress bar; a long press was
  enough to restart normally. Cause unknown.
- The e-reader was sharing its USB disk, but the Mac did not see it. It came back after a full
  restart.

## Repository contents

`docs/` is the **French reference** documentation; `docs/en/` is its **English** version, with the
same file names.

```
README.md            this document
README.fr.md         French version of this document (reference)
LICENSE              AGPL-3.0 (full text)
MD5SUMS              checksums of the files installed on the e-reader (paths relative to /home)
docs/                detailed documentation, French reference (hardware, screen, buttons, stylus,
                     KOReader, boot menu, Notes, SSH, direct display, telnet, USB, date, kernel, test log, safety)
docs/en/             the same documentation in English (test log: summary only)
docs/demo/           fictitious documents to try the direct display, and the program that creates them
docs/images/         simulated previews (menu, Notes)
docs/photos/         photos of the e-reader (menu, KOReader, return to Samsung, second kernel, direct display)
src/epdtest/         screen test tool (C without libc) + build.sh
src/tsp2ev/          stylus -> input events bridge (C without libc) + build.sh
src/notes_e60/       Notes program (C without libc, built-in DejaVu font)
src/tsp2ev_notes/    variant of tsp2ev for Notes (eraser end of the stylus)
src/menu_e60/        boot menu program (C without libc, built-in DejaVu font)
src/affiche_e60/     viewer for the pages sent by the Mac (C without libc), and protocol
src/ssh/             SSH server: patch, options and build of dropbear (sources to be
                     downloaded, see docs/en/ssh.md)
src/noyau/           EXPERIMENTAL: kernel modules e60_k3 and e60boot, tests on PC (GPL-2.0)
koreader-port/       files to copy into /home on the e-reader (same paths):
  E60/               KOReader, Notes and direct display launchers, menu script, ssh.sh, test scripts
  koreader/          files added/modified in KOReader
  patches/           the frontend/device.lua patch as a diff
scripts/Custom/      scripts run at startup ("bohwaz" firmware mod):
                     telnet (customrun.sh), one-time test of the menu (customrun_menu_test.sh),
                     telnet and SSH (customrun_ssh.sh)
scripts/phase2/      permarun.sh: menu at every startup (permanent installation)
scripts/ssh/         permarun.sh: menu and SSH at every startup, without telnet;
                     arreter_telnet.sh, and installer.sh to be run on the Mac
tools/traits2png.py  renders a Notes page as a high-definition PNG (Python 3)
tools/convertir_notes_mac/  converter for Mac: txt, docx, pdf
tools/envoyer_mac/   command for Mac: sends a document to the e-reader
tests/menu/          simulation of startup with the menu on a PC (qemu-arm + BusyBox)
tests/notes/         tests of Notes and its launcher on a PC
tests/notes_mac/     tests of the converter without a Mac (fake macOS tools)
tests/ssh/           tests of SSH and its installer under an emulated 2.6.29.4 kernel
tests/affiche/       tests of the direct display under the same kernel, with the real stylus driver
tests/envoyer_mac/   tests of the Mac command (fake macOS tools)
```

No binary is in the repository (a compiled package is in the [`telechargement`](https://github.com/salutatio/samsung-e60-koreader/tree/telechargement) branch): `epdtest`, `tsp2ev`, `menu_e60`, `notes_e60`, `tsp2ev_notes`,
`affiche_e60` and `dropbear` can be rebuilt with their `build.sh` (expected checksums in
[docs/en/koreader.md](docs/en/koreader.md#binary-checksums), [docs/en/menu.md](docs/en/menu.md),
[docs/en/notes.md](docs/en/notes.md#installation), [docs/en/affichage.md](docs/en/affichage.md#installation) and
[docs/en/ssh.md](docs/en/ssh.md#building-dropbear)).
The modules in `src/noyau/` are not provided compiled either.
Neither the KOReader package nor the Samsung binaries or firmware are included.

## Requirements

- A Samsung E60 whose firmware runs `/home/Custom/customrun.sh` at startup
  (firmware 1002.0 with the "bohwaz" modification, see [docs/en/telnet.md](docs/en/telnet.md)).
- A computer with an `arm-linux-gnueabi-gcc` cross compiler (for `tsp2ev`,
  `menu_e60`, `notes_e60`, `tsp2ev_notes`, `affiche_e60` and `dropbear`).
- The official **KOReader `kindle-legacy`** package (tested: v2026.07.1), downloaded from
  the KOReader *Releases* page.
- For the console (SSH or telnet, optional since V1): a trusted home Wi-Fi
  network. Telnet has **no password**; it is now only used to install SSH and as a fallback.

## Installation (summary)

Details: [docs/en/koreader.md](docs/en/koreader.md).

1. Connect the e-reader over USB, with Wi-Fi off: the internal memory (`/home` on the e-reader) appears
   as a disk. If not, see [docs/en/usb.md](docs/en/usb.md).
2. Unpack the KOReader `kindle-legacy` package and copy its `koreader/` folder
   to the root of the disk (→ `/home/koreader`).
3. Copy the contents of `koreader-port/` over it (→ `/home/E60/...` and
   `/home/koreader/...`), plus the compiled `tsp2ev` into `E60/`.
4. Check the checksums **on the USB disk** before ejecting:
   `md5sum -c MD5SUMS` (from the root of the disk, after copying `MD5SUMS` there). Optional
   files that are not installed (Notes, menu, SSH, direct display, telnet) are reported as missing.
   The `Custom/permarun.sh` listed there is the V1.4 one (menu and SSH); the menu-only one is reported
   as different, its checksum is in [docs/en/menu.md](docs/en/menu.md).
   On macOS: `md5 -r`, then compare.
5. Boot menu (V1): also copy `menu_e60` (compiled) and `menu_demarrage.sh` into
   `E60/`, then `scripts/Custom/customrun_menu_test.sh` under the name `Custom/customrun.sh`
   (one-time test), and finally, once the test is validated, `scripts/phase2/permarun.sh` under
   the name `Custom/permarun.sh` (permanent). Details: [docs/en/menu.md](docs/en/menu.md).
6. Notes (V1.3, optional): copy `notes_e60` and `tsp2ev_notes` (compiled) and
   `lancer_notes.sh` into `E60/`. The menu then offers the third choice. Details:
   [docs/en/notes.md](docs/en/notes.md#installation).
7. SSH (V1.4, optional): build `dropbear`, create a key, authorize it from telnet,
   then remove telnet from startup. Details: [docs/en/ssh.md](docs/en/ssh.md#installation).
8. Direct display (V1.5, optional, requires SSH): compile `affiche_e60`, then copy it with
   `lancer_affiche.sh` into `E60/`, with `scp -O`. Details: [docs/en/affichage.md](docs/en/affichage.md#installation).
9. For the telnet console alone (without the menu): copy `scripts/Custom/customrun.sh` and
   `telnet.sh` into `Custom/`.
10. Eject properly, restart the e-reader.

## Starting

**With the boot menu (V1)**: turn on the e-reader after a complete power-off
(long press); after the Samsung home screen, the menu appears. **Next** =
KOReader, **Prev** = Samsung interface, **Enter** = Notes (if installed), nothing
for 10 s = Samsung interface. To stop showing the menu:
create the empty file `E60/MENU_OFF` on the USB disk. Log: `/home/E60/menu.log`.

**From a console** (`ssh e60`, or `telnet <IP_DE_LA_LISEUSE>`, where the placeholder is the
e-reader's IP address):

```sh
setsid nohup sh /home/E60/lancer_koreader.sh </dev/null >/dev/null 2>&1 &
```

The session is cut (Wi-Fi is stopped to free the stylus). KOReader
appears after a few seconds. To leave it: KOReader menu → **Exit**;
the Samsung interface comes back by itself. Log: `/home/E60/koreader.log`.

Buttons-only variant (Wi-Fi and console kept):

```sh
KO_E60_STYLET=0 setsid nohup sh /home/E60/lancer_koreader.sh </dev/null >/dev/null 2>&1 &
```

**From the Mac (V1.5)**, with SSH open and Wi-Fi on:

```sh
zsh tools/envoyer_mac/Envoyer_E60.command document.pdf
```

Next and Prev turn the pages, Enter redraws, Back quits. Wi-Fi is then off: turn it back on
before the next transfer.

## Photos

| Boot menu (V1) | After "Next" | After "Prev" or 10 s |
|---|---|---|
| <img src="docs/photos/menu_demarrage.jpg" alt="Boot menu" width="240"> | <img src="docs/photos/lancement_koreader.jpg" alt="KOReader starting" width="240"> | <img src="docs/photos/retour_samsung.jpg" alt="Return to the Samsung interface" width="240"> |

| Direct display (V1.5): page of a PDF | Map | Test chart, before | Test chart, after (version 3) |
|---|---|---|---|
| <img src="docs/photos/affichage_carnet.jpg" alt="Page of a fictitious PDF" width="200"> | <img src="docs/photos/affichage_carte.jpg" alt="Fictitious map" width="200"> | <img src="docs/photos/affichage_mire.jpg" alt="Reading test chart" width="200"> | <img src="docs/photos/affichage_mire_v3.jpg" alt="Reading test chart, version 3" width="200"> |

The displayed documents are fictitious ([docs/demo/](docs/demo/)). The screen only has 8 grays; version 3 of the Mac
command composes the intermediate tints ([docs/en/ecran.md](docs/en/ecran.md#with-the-mac-command-version-3)).

## Roadmap

- ~~**V1**: "KOReader or Samsung" menu at startup~~: done (Samsung by default after 10 s).
- ~~**V1.1**: permanent installation of the menu (phase 2), test of the Prev button~~: done.
- Understand the startup that got stuck once.
- Battery level in KOReader.
- Sleep / wake.
- Wi-Fi during KOReader (currently turned off to free the stylus).
- Later: stylus eraser in KOReader.
- ~~**V1.2**: first start of a second kernel from RAM~~: done,
  experimental ([docs/en/noyau.md](docs/en/noyau.md)).
- Second kernel: try a modified kernel.
- ~~**V1.3**: "Notes", stylus writing and conversion on a Mac~~: done.
- Notes: measure the visible delay.
- ~~**V1.4**: key-based SSH instead of telnet~~: done.
- SSH: measure the effect of sleep on how long the port stays open.
- ~~**V1.5**: direct display from the Mac~~: done.
- Direct display: try it for several hours.
- Notes, under consideration: line-by-line recognition, comparing several readings.

## Safety

Read [docs/en/securite.md](docs/en/securite.md) **before** doing anything. In particular:
never draw on the screen while the Samsung interface is running (the boot menu
waits for MainApp to stop completely before displaying anything), never
`kill -9` `tsp2ev`, never touch the system partitions (including
`/dev/mmcblk0p7`, the fallback kernel) or the firmware update files, never call the ioctls that
write the screen waveform to flash memory ([docs/en/ecran.md](docs/en/ecran.md#grays-16-levels-accepted-8-shown)). The jump to
a second kernel (`e60boot`) remains experimental: it can freeze the e-reader and force you to remove the
battery ([docs/en/noyau.md](docs/en/noyau.md)).

Telnet gives everyone on the local network root access to the e-reader, without a password: prefer SSH
([docs/en/ssh.md](docs/en/ssh.md)). Never expose the e-reader to the Internet, and never copy a private key
onto it.

## Credits

- [KOReader](https://github.com/koreader/koreader) and its contributors: the whole reader,
  and the `kindle-legacy` package (glibc ≤ 2.5), which runs as is on the E60.
- The *e60-open* community project and the "bohwaz" firmware modification, which
  documented the e-reader and opened the door to personal scripts.
- [Dropbear](https://matt.ucc.asn.au/dropbear/dropbear.html) (Matt Johnston and contributors) and
  [musl](https://musl.libc.org/), for the SSH server.
- Samsung, for the GPL kernel sources (`s3c_epd`, `s5pc100_tsp` and `mod_usb` drivers), read to
  understand the ioctls and the USB connection.

## License

AGPL-3.0-or-later (see [LICENSE](LICENSE)). The font glyphs built into `menu_e60`
(`src/menu_e60/font_data.h`), `notes_e60` (`src/notes_e60/police.h`) and `affiche_e60`
(`src/affiche_e60/police.h`) are derived from DejaVu Sans Bold (Bitstream Vera /
DejaVu license, see [src/menu_e60/FONT_LICENSE.txt](src/menu_e60/FONT_LICENSE.txt)). The files derived from KOReader
(`koreader-port/koreader/...`, the `frontend/device.lua` patch) are under AGPL-3.0
like KOReader. See [koreader-port/README.md](koreader-port/README.md).

Exception: the contents of `src/noyau/` (kernel modules, tests and vanilla kernel patch) are
a separate work, under **GPL-2.0** only, like the Linux kernel; see
[src/noyau/LICENSE.GPL-2.0](src/noyau/LICENSE.GPL-2.0). The test kernel patch
`tests/ssh/noyau_essai_reseau.patch` and the test module `tests/affiche/noyau/` (`Kbuild`, `faux_e60.c`,
`init_module.c`) are also under GPL-2.0: this module includes Samsung's stylus driver, `s5pc100_tsp.c`, not provided here,
which declares itself `GPL v2`.

Dropbear and musl, compiled by `src/ssh/build.sh`, keep their permissive licenses (MIT for
the most part): [src/ssh/LICENSE.dropbear](src/ssh/LICENSE.dropbear) and
[src/ssh/LICENSE.musl](src/ssh/LICENSE.musl). `src/ssh/e60.patch` follows the Dropbear license.

## Disclaimer

Personal project, **without warranty**. You use it **at your own risk**: a
handling mistake can freeze the e-reader (battery removal required) or, if
the safety rules are not followed, damage it. This project is not affiliated with
Samsung or with the KOReader project.
