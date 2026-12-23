# Direct display from the Mac (V1.5)

*French version: [affichage.md](../affichage.md) (reference)*

One command sends an image, a PDF or a text file from the Mac to the e-reader, which displays it full screen right
away. Pages are then turned with the buttons. The transfer goes through **SSH** ([ssh.md](ssh.md)), already in place: no
other port is opened, and nothing leaves the local network.

<p>
<img src="../photos/affichage_carnet.jpg" alt="Page of a fictitious PDF displayed on the e-reader, photo of the screen" width="300">
<img src="../photos/affichage_carte.jpg" alt="Fictitious map displayed on the e-reader, photo of the screen" width="400">
</p>

*Photos of the e-reader, straightened and cropped. The documents are invented ([demo/](../demo/)).*

- The Mac does all the work: it converts each page to 600x800 pixels. The e-reader only receives finished pages.
- The pages stay in RAM (`/tmp`), never in `/home`. They disappear when you quit.
- Nothing is started at boot: the viewer only runs while something is displayed.

## Usage

E-reader on, showing the Samsung interface, **Wi-Fi on**, USB cable unplugged, and SSH open, therefore **less than 60 min
after startup** ([below](#ssh-closes-60-min-after-startup)).

```sh
zsh tools/envoyer_mac/Envoyer_E60.command document.pdf
```

Or, without typing anything else: `zsh`, a space, then drag the command and the file into Terminal. A new transfer
replaces the displayed document, without quitting. The messages of the command are in French.

| Files | Display |
|---|---|
| png, jpg, heic, gif (first image), tiff | one page, whole image centered |
| pdf | all pages, 60 at most |
| txt, md | text as is |

| Option | Effect |
|---|---|
| `--pages 3-10` | only these pages (or `--pages 5`); pdf and text |
| `--remplir` (fill) | fills the screen by cropping what sticks out; images and pdf |
| `--marges` (margins) | removes the white margins, same frame on every page; pdf |
| `--page-entiere` (whole page) | print-ready PDF: also shows the bleed and the crop marks; otherwise, only the trimmed page |
| `--tourner 90` (rotate) | rotates by 90, 180 or 270 degrees, clockwise |
| `--trame oui\|non` (dithering, yes or no) | dithering everywhere or nowhere; otherwise automatic: photos dithered, flat tints (maps, tables) as a fine regular grid, text and lines never |
| `--contraste simple\|fort` (contrast, simple or strong) | darkens thin, pale gray text; leaves white, flat backgrounds, photos and light text on dark untouched |
| `--taille 24` (size) | text size in screen dots, from 12 to 60; text |
| `--apercu DOSSIER` (preview, folder) | writes what the screen would show as PNG files, with its real grays (black appears as dark gray), without sending anything |
| `--etat` (status) | page currently displayed |
| `--arret` (stop) | quits the display and returns to the Samsung interface; the e-reader's Wi-Fi turns off |
| `--diagnostic` | checks every building block of the conversion on this Mac, without the e-reader |
| `--mesure` (measure) | with a file: details of the conversion time |
| `--aide` (help) | full help |

The SSH host is `e60` (the one in `~/.ssh/config`, see [ssh.md](ssh.md#6-short-name-in-sshconfig)); for another one:
`E60_HOTE=nom` (name) before the command. Nothing is sent anywhere but to the e-reader; the temporary files on the Mac
are deleted at the end.

To try it without a personal document: [carte_fictive.png](../demo/carte_fictive.png) (map),
[paysage_fictif.jpg](../demo/paysage_fictif.jpg) (landscape) and [carnet_fictif.pdf](../demo/carnet_fictif.pdf)
(notebook), four pages with crop marks and a readability test chart. Everything in them is computed by
[creer_demo.py](../demo/creer_demo.py).

### Buttons

| Button | Effect |
|---|---|
| Next, Down, Right | next page |
| Prev, Up, Left | previous page |
| Enter | redraws the page (removes ghosting) |
| Back or Home | quits, returns to the Samsung interface |

The stylus, volume, Menu and power buttons have no effect. Quick presses do not pile up: the screen goes
straight to the final page.

### After quitting

**Wi-Fi is off, and SSH with it.** To send another document, first turn Wi-Fi back on in the Samsung
interface. The explanation is [below](#why-quitting-turns-off-wi-fi-and-ssh).

## Installation

Prerequisites: SSH installed ([ssh.md](ssh.md#installation)) and `E60/tsp2ev` present. The latter already is with
KOReader; here it is used to check that the stylus is free, not to read it.

Two files to copy, without touching anything else:

| File (repository) | On the e-reader | Expected md5 |
|---|---|---|
| `src/affiche_e60/affiche_e60` (compiled) | `E60/affiche_e60` | `fe4af97aa2c85b05dfd863ad42ae2727` |
| `koreader-port/E60/lancer_affiche.sh` | `E60/lancer_affiche.sh` | `51828479e64597810437f41329e97f27` |

```sh
sh src/affiche_e60/build.sh
scp -O src/affiche_e60/affiche_e60 koreader-port/E60/lancer_affiche.sh e60:/home/E60/
ssh e60 'cd /home/E60 && md5sum affiche_e60 lancer_affiche.sh && ls -l tsp2ev'
```

Compare the checksums; keep the USB cable unplugged during the copy. No restart is needed.

First test, with the battery accessible and no document open in the Samsung interface:

```sh
ssh e60 'sh /home/E60/lancer_affiche.sh demarrer'
```

The expected answer is `AFFICHE PRET` ("display ready"), with a white screen and the text « Affichage direct : en
attente d'une page » (Direct display: waiting for a page). The Back button brings back the Samsung interface.

**Uninstalling**: delete `E60/affiche_e60`, `E60/lancer_affiche.sh` and `E60/affiche.log`. Keep
`E60/mainapp.env`, shared with KOReader and Notes.

## What you need to know

### Why quitting turns off Wi-Fi and SSH

This is not a defect, but a protection for the stylus.

1. The Samsung interface (MainApp) opens the stylus when it starts. The two Wi-Fi programs it launches,
   `wpa_supplicant` and `udhcpc`, **inherit** it and keep it open, even once MainApp is stopped.
2. During the display, Wi-Fi stays on: these two programs therefore still hold the old access to the stylus.
3. If MainApp were restarted like this, it would turn off Wi-Fi by itself shortly afterwards. Closing the old access
   would then stop the reading of the stylus in the kernel: **dead stylus**.
4. After that, stopping MainApp (for KOReader, Notes or another display) could block it for good in **state D**:
   impossible to kill, battery to be removed.

These effects were reproduced in a virtual machine with the real stylus driver
([resultats_stylet.txt](../../tests/affiche/resultats_stylet.txt), cases A and B). `lancer_affiche.sh` therefore stops
`udhcpc` and `wpa_supplicant` **just before** restarting MainApp, as KOReader and Notes do, then checks that the stylus is
free (case C). On the e-reader, the stylus works again after every return. Driver details: [stylet.md](stylet.md).

### A white screen before the first page

Electronic ink keeps traces of the previous image: in the first tests, the icons of the Samsung
interface remained visible behind the document. Going through an entirely white screen made them disappear.
The viewer therefore shows one before the first page, or the waiting screen, which is also white. When turning pages,
slight ghosting may come back: **Enter** removes it.

### SSH closes 60 min after startup

This is the normal SSH setting ([ssh.md](ssh.md#60-min-duration)). After that time:

- the displayed document stays, and so do the buttons; quit with **Back**;
- nothing more can be sent: restart the e-reader, or extend the duration (`E60/ssh/DUREE`).

### Grays and readability

The screen accepts 16 levels but only shows 8, about 6 of them clearly distinct ([ecran.md](ecran.md#grays-16-levels-accepted-8-shown)).
The Mac command (version 3) takes this into account. Photos are dithered. A flat tint is rendered as a fine grid of two
grays, which gives intermediate tints. Text and lines take the nearest gray.

Observed on the e-reader with the fictitious documents:

- test chart: the 16 boxes are in the right order, each lighter than the one before
  ([measurements](ecran.md#with-the-mac-command-version-3));
- map: 20 to 40, 40 to 80 and over 80 can be told apart; "under 5" and "5 to 10" remain close;
- the grid is visible up close;
- the continuous gradient of the test chart shows thin vertical streaks, cause not established;
- 6 or 7 point text remains hard to read;
- light gray text (165 and 195 out of 255) remains very pale: try `--contraste`;
- a landscape image is better rotated (`--tourner 90`).

## Safety

Same rules as KOReader and Notes ([securite.md](securite.md)):

- **Never two programs on the screen.** `lancer_affiche.sh` only stops MainApp in a stable state A, and only draws
  once MainApp is gone. `affiche_e60` checks again before each drawing and every 0.5 s; if in doubt, it stops.
- **Shared lock**: KOReader, Notes, the boot menu and the display exclude each other.
- **MainApp is always restarted**, even if the viewer or its launcher is killed. Only exception: a viewer stuck
  in the screen driver. `arret` then answers `AFFICHE REFUS : afficheur bloque...` ("refused: viewer stuck"); if it does
  not recover, remove the battery.
- **Doubtful stylus**: if it is not released on quitting, `demarrer` then refuses. Restart the e-reader **before**
  opening KOReader or Notes, which do not know about this case.
- A batch is only displayed after its names, sizes and md5 sums are checked, out of the computer's reach. Symbolic
  links are refused. A refused batch leaves the current display intact.
- Only one type of refresh is used: full and synchronous (`eFULL`), the first one verified on the e-reader.
- No file in `/home` stays open during the display.

Whoever has the SSH key can display anything, but already has root access ([ssh.md](ssh.md#limits)).

## Protocol

For writing a client on another system. Original text (in French):
[PROTOCOLE.md](../../src/affiche_e60/PROTOCOLE.md) (v1.1).

**A page**: raw file of **240,000 bytes**, without a header. 600x800 pixels, 4 bits per pixel, 300 bytes per line,
from top to bottom. Pixel with an even x coordinate in the **high** nibble; 0 = black, 15 = white.

**A batch**: a folder `/tmp/affiche/envoi.ID/` containing `p0001.raw`, `p0002.raw`… without gaps, 60 pages at most, and
`lot.md5`: one line `md5  pNNNN.raw` per page (two spaces, output of `md5sum`). `ID`: 1 to 32 characters among
`A-Z a-z 0-9 _ -`.

```sh
ssh e60 'sh /home/E60/lancer_affiche.sh place'
ssh e60 'mkdir -p /tmp/affiche/envoi.essai1'
scp -O p*.raw lot.md5 e60:/tmp/affiche/envoi.essai1/
ssh e60 'sh /home/E60/lancer_affiche.sh montrer essai1'
```

| Command | Effect | Last line written | Code |
|---|---|---|---|
| `demarrer` (start) | stops MainApp by the rules, starts the viewer, returns | `AFFICHE PRET` or `AFFICHE REFUS : raison` | 0 / 1 |
| `place` (room) | number of pages accepted, from 0 to 60 | a number | 0 |
| `montrer ID` (show) | checks the batch and displays it, page 1; starts the viewer if needed | `AFFICHE OK n` or `AFFICHE REFUS : raison` | 0 / 1 |
| `arret` (stop) | quits the viewer, restarts MainApp | `AFFICHE ARRETE`, or `AFFICHE REFUS : raison` if stopping fails | 0 / 1 |
| `etat` (status) | page displayed (`0/0`: viewer started, no document) | `AFFICHE page i/n` or `AFFICHE ARRETE` | 0 |

- `demarrer` and `montrer` detach the viewer: it survives the end of the SSH session.
- `place` keeps 8 MB free in `/tmp` and counts the displayed batch, because the old and the new one coexist for a while.
- `montrer` deletes transfers abandoned for more than 10 min, and any refused batch.
- Log: `/tmp/affiche_e60/journal`, copied to `E60/affiche.log` on quitting.

In the script comments, `PROTOCOLE.md` is the file above and `LISEZMOI.md` is replaced by this document.

## Limits

- Still images only: a full refresh takes about 1 s. This is not a second screen.
- 60 pages per transfer, fewer if `/tmp` is in use. No zoom or search on the e-reader.
- Quitting turns off Wi-Fi; SSH closes after 60 min.
- No sleep during the display, with Wi-Fi on: the battery drains faster (not measured).
- Do not plug in the USB cable during the display: not tested on the e-reader.
- The provided command only works on a Mac; elsewhere, follow the protocol.

## Test status

### On the e-reader (December 23, 2026)

| Test | Result |
|---|---|
| Installation of the two files, md5; `place` | ✅ 60 pages |
| `demarrer`: waiting screen | ✅ sharp |
| Image: orientation, centering, grays | ✅ |
| Image rotated by 90 degrees, dithering off: small text readable | ✅ |
| PDF with several pages; buttons | ✅ (button by button detail not recorded) |
| New document sent without quitting | ✅ |
| PDF with crop marks: only the trimmed page is displayed | ✅ |
| Duration of a PDF transfer, conversion included | about 1 min, measured only once |
| White screen before the first page | ✅ ghosting gone |
| Enter: removes ghosting | ✅ |
| Back: Samsung interface, stylus active, Wi-Fi off | ✅ at every cycle |
| SSH after turning Wi-Fi back on | ✅ |
| Fictitious map and notebook sent by version 3 of the command | ✅ displayed; limits [above](#grays-and-readability) |

### On a real Mac (December 23, 2026, macOS 27.2.1, version 3)

| Test | Result |
|---|---|
| `--diagnostic` | ✅ 30 out of 30 |
| Conversion of a 12-page PDF, one process | 0.98 s per page |
| The same, four processes | 0.28 s per page |

The command chooses the number of processes by itself: half of the cores, four at most. Times recorded on a single Mac, without the transfer.

### In a virtual machine only

`tests/affiche/` starts a 2.6.29.4 kernel in `qemu-system-arm` with the e-reader's BusyBox and glibc, the project's
SSH server and the **real stylus driver**. The screen, the buttons and MainApp are **fakes** there.
**198 tests passed out of 198** ([resultats_essais.txt](../../tests/affiche/resultats_essais.txt)). Only seen there:

- refusal of damaged, incomplete, oversized or booby-trapped batches (symbolic links, unexpected names);
- `/tmp` full; connection cut during the transfer or `montrer`;
- `arret` command; exclusion with KOReader, Notes and the menu;
- viewer or launcher killed, viewer stuck, MainApp resisting or coming back by itself;
- `/home` unmounted during the display; stylus marked as doubtful; return without a saved environment.

### Mac command, without a Mac

`tests/envoyer_mac/` runs the complete command with fake macOS tools, and compares its calculations with a second
implementation in Python. **112 tests passed out of 112**
([resultats_tests.txt](../../tests/envoyer_mac/resultats_tests.txt)).

The screen is simulated there from the 8 measured grays. Three comparisons are kept, version 2 on the left, version 3
on the right; view them at 100%, because scaling the image down distorts the grid:
[map](../../tests/envoyer_mac/comparaison/carte_p1.png),
[notebook, page 2](../../tests/envoyer_mac/comparaison/carnet_p2.png),
[notebook, page 4](../../tests/envoyer_mac/comparaison/carnet_p4.png).

### Not verified

- Running for hours: Wi-Fi without MainApp, power consumption.
- The end of the 60 min of SSH during a display.
- Conversion on a second Mac.

## Building and tests on a PC

```sh
sh src/affiche_e60/build.sh
# expected: fe4af97aa2c85b05dfd863ad42ae2727  affiche_e60
```

C without libc, same toolchain as `notes_e60` (`arm-linux-gnueabi-gcc` 13.3.0), and same font (`police.h`, DejaVu).

To run the tests again, you need, in addition to the prerequisites in [ssh.md](ssh.md#in-emulation), Samsung's GPL kernel
sources ([noyau.md](noyau.md)), for the stylus driver, and an installation of musl. None of this is provided.

```sh
sh src/tsp2ev/build.sh
sh src/ssh/build.sh
arm-linux-gnueabi-gcc -static -Os -o tests/ssh/ajout_hasard tests/ssh/ajout_hasard.c
export NOYAU_SRC=... NOYAU_OBJ=... RACINE=... TSP=... MUSL=...    # see the top of construire_banc.sh
sh tests/affiche/construire_banc.sh /tmp/banc
python3 tests/affiche/essais.py /tmp/banc
python3 tests/affiche/etude_stylet.py /tmp/banc
```

About 4 min, four virtual machines at a time (`PARALLELE=2` to use fewer). The `mac` group makes the real
Mac command, with fake macOS tools, talk to the real script; it is skipped if `tools/envoyer_mac` or
`tests/envoyer_mac` is missing.

The Mac command is a single file, assembled from `tools/envoyer_mac/src/`. Its tests use neither a Mac nor an e-reader,
and take about 2 min:

```sh
sh tools/envoyer_mac/construire.sh
# expected (md5): 10a3627eea9cdd09170b25e743b34300  Envoyer_E60.command
python3 tests/envoyer_mac/test_tout.py
```

You need `zsh`, `node`, `poppler-utils` and, for Python, Pillow, numpy, reportlab and pypdf, plus the Liberation fonts.

To rebuild the fictitious documents (Pillow, numpy, reportlab, DejaVu fonts): `python3 docs/demo/creer_demo.py DOSSIER`.
