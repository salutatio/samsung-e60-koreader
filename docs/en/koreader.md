# KOReader port: files, installation, starting

*French version: [koreader.md](../koreader.md) (reference)*

## Principle

- Official **KOReader `kindle-legacy` v2026.07.1** package, used **as is** (binaries
  not recompiled). Checksum of the tested zip:
  `53cc4767860172d78b5dfc2f352a0cdb  koreader-kindle-legacy-v2026.07.1.zip`.
- Addition of a `samsunge60` "device" in KOReader, selected by the environment
  variable `KO_E60=1` set by the launcher (no automatic detection, so as
  never to disturb other devices).
- A Lua screen driver for `s3c_epd`, a stylus bridge in C (`tsp2ev`), and a shell
  launcher that stops and then restarts the Samsung interface.

## Files of the port (paths relative to `/home` on the e-reader)

| File | Role |
|---|---|
| `koreader/frontend/device.lua` | modified KOReader file: 5 lines at the start of `probeDevice()` (see `koreader-port/patches/frontend_device.lua.diff`) |
| `koreader/frontend/device/samsunge60/device.lua` | device description: screen, buttons (`event0`), stylus (tsp2ev FIFO), no sleep, no battery |
| `koreader/frontend/device/samsunge60/event_map.lua` | button codes → KOReader keys |
| `koreader/ffi/framebuffer_s3cepd.lua` | screen driver (ioctl `0x4004405a`), see [ecran.md](ecran.md) |
| `E60/lancer_koreader.sh` | launcher (BusyBox ash) |
| `E60/tsp2ev` | stylus bridge, **to be compiled** (`src/tsp2ev/build.sh`) |
| `E60/test_e60.lua` | standalone LuaJIT display test |
| `E60/test_stylet.sh` | stylus test (`tsp2ev --afficher`) |
| `Custom/epdtest` | screen test tool, **to be compiled** (`src/epdtest/build.sh`), optional |

## Binary checksums

Compiled with `arm-linux-gnueabi-gcc` 13.3.0 (Ubuntu 24.04); the build is
reproducible (identical checksums were obtained again while
preparing this repository):

| Binary | md5 |
|---|---|
| `tsp2ev` (`src/tsp2ev/build.sh`) | `7024f98d89126360b655243fe1f6eb9e` |
| `epdtest` (`src/epdtest/build.sh`) | `6eea9b48b899c180c34baf0abbf272da` |
| `menu_e60` (`src/menu_e60/build.sh`, V1.3, see [menu.md](menu.md)) | `49dd61a87809f3b659d696346703ac93` |
| `notes_e60` (`src/notes_e60/build.sh`, V1.3, see [notes.md](notes.md)) | `3dfe09d0086a3dc295aeb7110a609c48` |
| `tsp2ev_notes` (`src/tsp2ev_notes/build.sh`, V1.3, see [stylet.md](stylet.md#tsp2ev_notes-variant-v13)) | `adffa0c999b34b6fabb00f63e3451ca1` |
| `dropbear` (`src/ssh/build.sh`, V1.4, see [ssh.md](ssh.md#building-dropbear)) | `be3bc4c81570bbaf437cbc4334a63d97` |
| `affiche_e60` (`src/affiche_e60/build.sh`, V1.5, see [affichage.md](affichage.md#installation)) | `fe4af97aa2c85b05dfd863ad42ae2727` |

`src/tsp2ev/build.sh test` also compiles a unit test of the translation for the PC
(expected: `TEST REUSSI (0 echec(s))`, meaning "TEST PASSED (0 failure(s))").

## Installation

1. **Compile**: `sh src/tsp2ev/build.sh` (and optionally `sh src/epdtest/build.sh`);
   check the md5 sums above.
2. **Connect the e-reader over USB.** Do not connect it while a script is writing to
   `/home`.
3. **KOReader**: unpack the `kindle-legacy` zip; copy the `koreader/` folder to the
   root of the disk. On macOS, avoid `._*` files (for example
   `COPYFILE_DISABLE=1`, or `dot_clean` after copying).
4. **Port**: copy `koreader-port/E60/` to `E60/` and `koreader-port/koreader/` over
   `koreader/` (replaces `frontend/device.lua`, adds the other files), then the
   compiled `tsp2ev` into `E60/`.
5. **Check**: copy `MD5SUMS` to the root of the disk and run `md5sum -c MD5SUMS`
   (Linux) from that root. On macOS: `md5 -r <fichier>` (`<fichier>` = file) and compare. All the
   lines for installed files must be "OK" (exceptions: see the [README](../../README.md#installation-summary)).
6. Eject properly, restart, turn on Wi-Fi, connect with telnet
   ([telnet.md](telnet.md)).

## Starting

```sh
setsid nohup sh /home/E60/lancer_koreader.sh </dev/null >/dev/null 2>&1 &
```

Steps of the launcher:

1. Saves the environment of MainApp (`/home/E60/mainapp.env`), stops it (TERM, then
   KILL after 5 s); gives up if MainApp does not stop.
2. Stylus: stops `udhcpc`/`wpa_supplicant` (Wi-Fi off), checks state B
   (`tsp2ev --verifier`), starts `tsp2ev --fifo /tmp/e60_tsp.fifo`. On failure:
   buttons only.
3. `./luajit ./reader.lua /home/Books` with `KO_E60=1` (run again as long as the exit
   code is 85 = restart requested by KOReader).
4. Stops `tsp2ev` (SIGTERM, **never kill -9**), checks the return to state B.
5. **Always** restarts MainApp with its original environment.

Variables: `KO_E60_STYLET=0` (buttons only, Wi-Fi untouched), `KO_E60_DEBUG=1`
(`reader.lua -d`), `KO_E60_NIBBLE_SWAP=1` (reversed nibble order, fallback).

Logs: `/home/E60/koreader.log` (launcher), `/home/E60/tsp2ev.log`,
`/home/koreader/crash.log` (KOReader). Read them with `cat`/`tail`, **not `tail -f`** in
telnet (blocks the session).

## Going back

- Buttons only, without reinstalling anything: `KO_E60_STYLET=0` (above).
- Uninstall: delete `/home/koreader` and `/home/E60` (the Notes pages are separate, in
  `/home/Notes_E60`). The Samsung system is
  never modified (everything is in `/home`).

## Device parameters on the KOReader side (excerpt)

`display_dpi = 167`, `hasKeys`, `hasDPad`, `isTouchDevice` (if the FIFO exists),
`hasMultitouch = no`, `hasBattery = no`, `hasWifiToggle = no`, `canSuspend = no`,
`canUseCBB = no` (the C blitbuffer does not handle BB4), `canUseWAL = no` (RFS/old kernel).
