# Boot menu "KOReader, Samsung or Notes" (V1, third choice added in V1.3)

*French version: [menu.md](../menu.md) (reference)*

At every full startup, after the Samsung splash screen, the e-reader displays a menu:

- **Next** button (next page) → **KOReader**;
- **Prev** button (previous page) → **Samsung interface**;
- **Enter** button (center of the pad, keyboard open) → **Notes** ([notes.md](notes.md));
- **no button pressed for 10 s** → Samsung interface (default choice).

Notes is offered only if `E60/notes_e60` and `E60/lancer_notes.sh` are present and not empty.
Otherwise the menu keeps its two original choices, with exactly the same screen.

The menu appears only after a **full power-off** (long press). A short press only puts the
e-reader to sleep: `rcS` does not run on wake-up, so there is no menu.

Telnet and a computer are no longer needed to start KOReader. When you leave KOReader
(menu → Exit) or Notes (« Quitter » (Quit) or the Back button), the Samsung interface comes back.

<p><img src="../photos/menu_trois_choix.jpg" alt="Three-choice menu, photo of the screen" width="300"></p>

*Photo of the screen of the real e-reader, cropped and straightened: the V1.3 menu.*

<p>
<img src="../photos/menu_demarrage_clavier.jpg" alt="Two-choice boot menu on the e-reader" width="300">
<img src="../photos/lancement_koreader.jpg" alt="KOReader starting" width="300">
<img src="../photos/retour_samsung.jpg" alt="Return to the Samsung interface" width="300">
</p>

*Photos of the real e-reader: the two-choice menu (V1), the screen displayed after Next, the screen displayed
before the return to the Samsung interface.*

Previews generated in simulation (exact image written to the framebuffer, converted by
`tests/menu/fb2png.py`):

<p>
<img src="../images/apercu_menu_notes.png" alt="Preview of the three-choice menu (simulation)" width="300">
<img src="../images/apercu_menu.png" alt="Preview of the two-choice menu, without Notes (simulation)" width="300">
<img src="../images/apercu_message.png" alt="Preview of the message (simulation)" width="300">
</p>

## Files

| File (repository) | On the e-reader | Role |
|---|---|---|
| `koreader-port/E60/menu_demarrage.sh` | `/home/E60/menu_demarrage.sh` | menu script (waiting, stopping MainApp, choice, restarting it) |
| `src/menu_e60/` → `menu_e60` | `/home/E60/menu_e60` | C program without libc that draws the menu and reads the buttons |
| `koreader-port/E60/lancer_koreader.sh` | `/home/E60/lancer_koreader.sh` | KOReader launcher (new version, accepts MainApp being already stopped) |
| `koreader-port/E60/lancer_notes.sh`, `notes_e60`, `tsp2ev_notes` | `/home/E60/` | Notes, optional ([notes.md](notes.md)) |
| `scripts/Custom/customrun_menu_test.sh` | `/home/Custom/customrun.sh` | **phase 1**: one-time test (telnet + menu, once only) |
| `scripts/phase2/permarun.sh` | `/home/Custom/permarun.sh` | **phase 2**: menu at every startup |
| `scripts/ssh/permarun.sh` | `/home/Custom/permarun.sh` | V1.4: menu **and SSH** at every startup, replaces the previous one ([ssh.md](ssh.md)) |
| `tests/menu/` | — | simulation on a PC (`simulation.sh`, `fb2png.py`, results) |

`tsp2ev` (V0) is also required: `menu_demarrage.sh` uses it to check the state
of the stylus (`tsp2ev --verifier`), and KOReader uses it for the stylus.

## How it works

`rcS` (the firmware startup script) runs `customrun.sh` or `permarun.sh` **in the
foreground, before MainApp**. These scripts only start `menu_demarrage.sh`
**detached** (`setsid nohup ... &`) and return immediately: startup
is never delayed or blocked.

`menu_demarrage.sh` then proceeds as follows:

0. `E60/MENU_OFF` exists → immediate exit, nothing is touched. Lock
   (`/tmp/menu_demarrage.lock`) against a double start.
1. **Waiting for state A**: MainApp started and holding the stylus with `ktouchparserd` active
   (`tsp2ev --verifier` = 1), checked every 2 s, for **90 s at most**, then confirmed
   3 s later (same pid, same state). Otherwise: nothing is touched, the Samsung
   interface stays. Reason: stopping MainApp between the opening of the stylus and the start of
   its parser would leave the process stuck in state D (see [stylet.md](stylet.md)).
2. MainApp's environment is saved (`/proc/PID/environ` → `E60/mainapp.env`),
   then MainApp is stopped (SIGTERM, SIGKILL after 5 s). If MainApp does not stop:
   **abort without drawing anything**.
3. `menu_e60 menu 10 notes` (without `notes` if Notes is not installed) draws the menu (full eFULL refresh), then reads
   `/dev/input/event0`, opened only **after** the display (buttons pressed
   earlier are ignored):
   code 11 (Next) → exit code 10, code 19 (Prev) → 20, code 10 (Enter, only with `notes`) → 40,
   timeout → 30.
   Each call to `menu_e60` is monitored: if it does not return in time, it is
   killed and the Samsung interface comes back.
4. Next: message « Lancement de KOReader / Veuillez patienter… » (Starting KOReader / Please wait…), then
   `lancer_koreader.sh` (which turns off Wi-Fi, starts `tsp2ev` and KOReader, and restarts
   MainApp on exit). Enter: same principle with `lancer_notes.sh`. Prev or timeout: message « Interface Samsung / Chargement… » (Samsung interface / Loading…),
   then MainApp is restarted with its original environment.

Whatever happens after MainApp has been stopped (error, unexpected code, signal received),
a `trap` restarts MainApp; a `menu_e60` that is still present is stopped first. Only exception: if
`notes_e60` cannot be stopped, MainApp is **not** restarted, because two display programs
would freeze the e-reader. You must then remove the battery.

### Safety rules applied

- **Never draw while MainApp is running** (concurrent display = frozen
  e-reader, observed in V0, see [securite.md](securite.md)): `menu_e60` is started
  only after confirming that MainApp has stopped.
- **Wait for state A** before stopping MainApp (no process stuck in state D).
- **Samsung by default**: 10 s without a button press, state A never reached, missing file,
  unusable screen or buttons → Samsung interface.
- **Nothing blocks `rcS`**: everything is detached.
- Exit codes of `menu_e60`: 1 usage, 2 screen (`/dev/fb0`) unusable,
  3 buttons unreadable. Code 2: direct return to Samsung; other errors: screen
  cleared, then Samsung.

## Installation

Prerequisites: V0 installed and working (KOReader, `tsp2ev`, `lancer_koreader.sh`),
see [koreader.md](koreader.md).

1. Compile `menu_e60`: `sh src/menu_e60/build.sh` (expected checksum below).
2. With the e-reader connected over USB, copy to `E60/`: `menu_e60`, `menu_demarrage.sh`, and the
   new version of `lancer_koreader.sh` (from `koreader-port/E60/`).
3. Verify the checksums on the USB drive (`MD5SUMS`).

### Phase 1: one-time test (recommended first)

Copy `scripts/Custom/customrun_menu_test.sh` under the name **`Custom/customrun.sh`**
(md5 `16ddb43fe4f8014adf4ec0b68b427d04`). This launcher starts the telnet console **and** the
menu. The firmware runs it **once only**, then renames it `customrun-DATE.sh`:
if something goes wrong, the next startup is normal (neither menu nor telnet).
To repeat the test, copy the file again.

### Phase 2: permanent menu (after validating phase 1)

Copy `scripts/phase2/permarun.sh` under the name **`Custom/permarun.sh`**
(md5 `092e8397b546e42a89d72afec0cb427d`). `rcS` runs it at **every** startup. The
telnet line in it is commented out (console without a password: uncomment it only on a
trusted home network).

Status: phase 2 is **installed and validated** on the test e-reader (December 22, 2026).

### Menu and SSH (V1.4, optional)

`scripts/ssh/permarun.sh` (md5 `da896485dd8f4e28f2e022b320857262`) replaces the phase 2 file. It
starts the menu in the same way, then SSH, without telnet. It is installed by `scripts/ssh/installer.sh`,
once SSH has been validated ([ssh.md](ssh.md#8-make-ssh-permanent-and-remove-telnet)). This is the one listed in
`MD5SUMS`: with the phase 2 file, `md5sum -c` reports `Custom/permarun.sh` as different,
which is normal.

Status: installed on the e-reader, SSH present and telnet absent after a restart. The display of the menu with
this file was not explicitly noted; in emulation, it does start the menu script (a dummy one).
`MENU_OFF` does not stop SSH (for SSH: `E60/SSH_OFF`).

### Moving to the three-choice version (V1.3)

Replace `E60/menu_e60` and `E60/menu_demarrage.sh`, then add the Notes files
([notes.md](notes.md#installation)). `permarun.sh` does not change. In simulation, a mix of
old and new files also works, with two choices only.

## Disabling / uninstalling

- **Disable without deleting anything**: create the empty file `E60/MENU_OFF` on the USB
  drive (delete it to re-enable). The menu then exits immediately without touching anything.
- **Uninstall phase 2**: delete `Custom/permarun.sh` (SSH then no longer starts either).
- Optional: delete `E60/menu_e60`, `E60/menu_demarrage.sh`, `E60/menu.log`,
  `E60/mainapp.env`. The old way of starting from telnet remains possible.

## Logs

- `E60/menu.log`: what the menu did (waiting for state A, stopping MainApp, `menu_e60`
  code, restarting). Limited to about 100 KB.
- `E60/koreader.log`: KOReader launcher (as in V0).
- `Custom/0_customrun_lance.txt`: date of the last run of the phase 1 launcher.

## Results measured on the e-reader

| Test | Result |
|---|---|
| Phase 1 (one-time `customrun.sh`: telnet + menu) | ✅ menu displayed after the Samsung splash screen, sharp and readable |
| Waiting time for state A | state A reached **8 s** after the script started |
| Menu appearance | about **+12 s** (state A + 3 s of confirmation + stopping MainApp) |
| Next → KOReader, **without telnet** | ✅ stylus active, exit code 0, `tsp2ev` stopped in 1 s, state B, MainApp restarted |
| No button for 10 s → Samsung | ✅ code 30, MainApp restarted |
| Prev → Samsung | ✅ code 20, MainApp restarted |
| Phase 2 (`permarun.sh`, permanent), after a full power-off | ✅ menu displayed, Next → KOReader, exit code 0 |

The three paths (Next, Prev, timeout) are therefore validated on the e-reader with the two-choice menu.

With the three-choice menu (V1.3, December 22 and 23, 2026):

| Test | Result |
|---|---|
| Display of the three-choice menu | ✅ |
| Enter → Notes, then return to Samsung | ✅ |
| Next → KOReader | ✅ |
| Prev → Samsung | ✅ reported by the user on December 23, 2026 |
| Display of the menu with the SSH `permarun.sh`, without telnet | ✅ reported by the user on December 23, 2026, after a full restart |

### Simulation on a PC

`tests/menu/simulation.sh` replays the startup with stubs (fake `rcS`, fake MainApp,
fake `tsp2ev`, fake `luajit`, button presses injected through a FIFO, screen = file); the real
ARM binary `menu_e60` runs under `qemu-arm`. 38 cases. The 14 original ones: Next, Prev, timeout, state A never
reached, screen failure, button failure, `menu_e60` stuck, missing files, `MENU_OFF`,
MainApp resisting SIGTERM, double start, launcher refused, signal during the menu,
non-regression of starting from telnet. The 24 new ones, with the real `lancer_notes.sh` and
`notes_e60`: Notes choice, crash, launcher missing or killed, stylus refused or busy, signals,
`notes_e60` impossible to stop, `/home` free after Notes, mix with the V1.2.2 files.
Result: **38 cases passed, 0 failed**
([resultats_simulation.txt](../../tests/menu/resultats_simulation.txt)).

```sh
sh src/menu_e60/build.sh                       # builds src/menu_e60/menu_e60
sh src/notes_e60/build.sh                      # builds src/notes_e60/notes_e60
SIM_ISOLE=1 unshare --pid --fork --mount-proc sh -c 'busybox ash tests/menu/simulation.sh; exit $?'
```

Only a few cases: `... simulation.sh next prev`. `unshare` (root) isolates the processes; without
it, `notes_coince` is skipped. To run several groups of cases in parallel, give each one
its own `unshare` and its own `SIM_DIR`. The `compat_*` and `notes_lanceur_absent` cases extract the old menu
from the git history: they need a full clone and the cross-compiler.

Prerequisites: `busybox`, `qemu-arm` (package `qemu-user`), Python 3 + Pillow for
`fb2png.py`. Do not run it on a machine where a process named `MainApp` is running
(without `unshare`, the simulation kills the ones it finds).

## Open, unexplained problems

Each seen only once, to be watched:

- **Startup stuck on the full Samsung progress bar.** `customrun.sh` was not
  run during that startup. A long press, then a normal restart, were enough. Cause
  unknown.
- **USB drive missing.** During a startup with the menu and telnet, the e-reader's drive
  did not appear on the computer. It came back after disabling the menu (`E60/MENU_OFF`)
  and a full restart. Very likely cause, since reproduced and fixed: `telnet.sh`
  (v3), started from `/home`, prevented it from being unmounted ([telnet.md](telnet.md)). A
  missing drive can also have other causes: see [usb.md](usb.md).

## Building `menu_e60` and font

```sh
sh src/menu_e60/build.sh
# expected: 49dd61a87809f3b659d696346703ac93  menu_e60
```

Same toolchain as `epdtest`/`tsp2ev` (`arm-linux-gnueabi-gcc` 13.3.0, without libc). The identical checksum
was obtained again while preparing this repository. `menu_demarrage.sh`:
`59232d63f2b230817633e8cbe24c53e3`. Two-choice version (V1 to V1.2.2): `menu_e60`
`301ea0e7574f68233efe89b8cf06f251`, `menu_demarrage.sh` `592b543165e6d0f340d13e304e926bac`.

The font is embedded as 4-bit bitmap glyphs in `font_data.h`, which is **provided**
in the repository so that the build is reproducible. To regenerate it (host tool,
Python 3 + Pillow, DejaVu Sans Bold font):

```sh
cd src/menu_e60
python3 -I genfont.py /usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf > font_data.h
```

(If `font_data.h` is missing, `build.sh` regenerates it this way.) With DejaVu 2.37 and
Pillow 13.0.0 / FreeType 2.14.3, the resulting file is identical to the one in the repository;
another version may give a slightly different rendering (and therefore a different checksum).
Font license: [src/menu_e60/FONT_LICENSE.txt](../../src/menu_e60/FONT_LICENSE.txt).
