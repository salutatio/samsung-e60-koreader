# Stylus: `s5p_tsp` driver and `tsp2ev` bridge

*French version: [stylet.md](../stylet.md) (reference)*

The E60's Hanwang digitizer is not an evdev device: it goes through a proprietary
driver (`s5pc100_tsp.c`, Samsung GPL source). `tsp2ev` (`src/tsp2ev/tsp2ev.c`,
C without libc) reads it and produces standard `input_event` events in a FIFO that
KOReader reads as a single-point touch screen.

## Summary

- Reading: `/dev/ttySAC2` (UART2) **then** `/dev/input/s5p_tsp`, `ioctl 3` (type 1 =
  Hanwang) then `ioctl 5` (creates the kernel thread `ktouchparserd`).
- 16-byte records `{x, y, pression, gomme}` (x, y, pressure, eraser); `read()` never blocks.
- Measurements: x 0..600, y 0..800, max pressure 1023; **direct screen coordinates** (x to the
  right, y down): no rotation or mirroring needed.
- `--fifo` output: `ABS_X` (0..599), `ABS_Y` (0..799), `ABS_PRESSURE` (0..1023),
  `SYN_REPORT`; single-point "legacy" protocol (`handleTouchEvLegacy` on the KOReader side).
- Modes: `tsp2ev --verifier` (verify; only reads /proc), `--afficher [s]` (display; test),
  `--fifo [chemin]` (daemon, `chemin` = path, default `/tmp/e60_tsp.fifo`).

## States A and B, dangers

- **State A**: MainApp (or its children `wpa_supplicant`/`udhcpc`, which inherited the same
  file description) holds `s5p_tsp`, and `ktouchparserd` is running.
- **State B**: nobody holds `ttySAC2`/`s5p_tsp`, no `ktouchparserd`.
  **tsp2ev only opens the stylus in state B.**

It is to reach state B that the launcher **turns off Wi-Fi** (stopping
`udhcpc`/`wpa_supplicant` after MainApp).

---

## Detailed notes (safety policy)


## Facts about the driver (s5pc100_tsp.c, Samsung GPL source) on which everything rests
- Data only if `/dev/ttySAC2` is open (IRQ requested when the tty is opened)
  AND if the kernel thread `ktouchparserd` is running (created by `ioctl(tsp, 5)` after `ioctl(tsp, 3, &type)`, type 1).
- Opening order of MainApp: ttySAC2 then s5p_tsp (opening s5p_tsp sets the UART to 19200).
- `read()` never blocks: 16-byte records `{x, y, pr, gomme}`, 0 = empty queue.
- **Danger 1**: `open(s5p_tsp)` resets the queues AND reinitializes the wait queue heads
  (breaks the other processes sleeping on them).
- **Danger 2**: the *release* (last close of an open description) always calls
  `end_parser_thread` → `wait_for_completion`. Without a thread: the closing process stays
  blocked forever (state D, impossible to kill). With a thread: the thread is stopped (global).
- `ioctl 6` (END_PARSER): never called.

## Why the stylus cannot be "shared" with another holder (situation A)
Situation A = MainApp (or its children wpa_supplicant/udhcpc, which **inherited the same
open description**) holds s5p_tsp, and ktouchparserd is running.
- If tsp2ev opens s5p_tsp itself: new description → reset of the queues and wait
  queues (danger 1), then when it closes, the release **stops the global thread**; the later
  close by wpa_supplicant/udhcpc (last holder of the other description) then happens
  without a thread → **blocked in state D**. Not closing does not help: the end of the process closes everything.
- Opening `/proc/PID/fd/11`: under Linux 2.6.29 this reopens the inode (new `struct file`,
  call to `->open`) → exactly the same problem.
- Retrieving the existing descriptor (SCM_RIGHTS, ptrace): impossible without the cooperation of the
  holder, or too risky.
- Issuing a second `ioctl 5` while a thread exists: unknown behavior.

## Chosen policy: always get back to situation B
Situation B = nobody holds ttySAC2/s5p_tsp and there is no ktouchparserd.
1. **The launcher** (never tsp2ev) stops MainApp, then udhcpc and wpa_supplicant (SIGTERM, then -9
   after 5 s). As long as at least one of them still holds MainApp's description, the thread is running;
   the last close (whatever the order) therefore stops it cleanly. **No danger.**
   Price: Wi-Fi (and telnet) is cut; it is in any case when MainApp is restarted
   (observed in D2).
2. The launcher checks state B with `tsp2ev --verifier` (code 0), otherwise it gives up and restarts MainApp.
3. `tsp2ev --afficher/--fifo` checks again by itself and **refuses (code 2)** if: MainApp is running,
   another process holds ttySAC2 or s5p_tsp, ktouchparserd exists, it has itself inherited one
   of these descriptors, or `/root/touch_type.conf` is not 1.
4. tsp2ev opens ttySAC2 then s5p_tsp, `ioctl 3` then `ioctl 5`, and **checks in /proc** that
   ktouchparserd has appeared (1 s, one second attempt). It closes s5p_tsp **only if the thread
   is running** (checked again just before; if it has disappeared: new `ioctl 3 + 5`). Its close therefore stops
   its own thread cleanly, and state B is restored.
5. The launcher stops tsp2ev (SIGTERM, **never kill -9**) **before** restarting MainApp, then
   restarts MainApp, which recreates its own state (thread included). The wpa_supplicant/udhcpc started
   later from MainApp are new processes: no problem.
6. If `ioctl 5` never creates a thread (unexpected case): tsp2ev stays waiting (state S),
   ignoring SIGTERM rather than exiting and getting blocked in state D; message in the log;
   the e-reader must be restarted.

### Signals
SIGTERM/SIGINT/SIGQUIT/SIGHUP/SIGPIPE are **blocked from startup** (so during the whole
open → ioctl 5 phase) and stay blocked; the loop polls `rt_sigpending` every ~15 ms.
No signal handler (so no sigreturn trampoline, no EINTR): equivalent to
"the handler sets a flag", but simpler. SIGTERM/INT/QUIT → clean stop; SIGHUP
ignored; SIGPIPE → EPIPE. SIGKILL cannot be blocked: `kill -9` after the thread has started
is in principle harmless (the release stops the thread), but during the fraction of a second
between the open of s5p_tsp and ioctl 5 it would leave the process in state D → never use it.

## Translation (--fifo mode)
- 16-byte `struct input_event` (32-bit timeval + type + code + value), `gettimeofday`
  timestamps, delays computed with `CLOCK_MONOTONIC` (insensitive to date changes).
- pr > 0: `ABS_X` (clamped 0..599), `ABS_Y` (0..799), `ABS_PRESSURE` (1..1023), only the
  values that change, then `SYN_REPORT`. Hover (pr = 0 without contact) ignored. Eraser (0/4) ignored
  (shown by --afficher).
- pr = 0 after contact → `ABS_PRESSURE 0` + `SYN`.
- Synthetic release if in contact and the queue has been empty for ≥ 100 ms (pen-up lost when the EPD
  driver empties the queues after a full refresh), or if a new point arrives more than
  100 ms after the previous one.
- FIFO: `mknod S_IFIFO 0600` (an old FIFO is deleted, a regular file is refused),
  opened `O_RDWR|O_NONBLOCK` (never blocks and no SIGPIPE), writes in batches ≤ 4096 bytes
  (atomic), batch dropped on EAGAIN. On stop: devices closed, FIFO closed, unlink.

## Initial proposal for lancer_koreader.sh (since integrated, see koreader-port/E60/lancer_koreader.sh)
```sh
# after stopping MainApp, before KOReader:
for p in $(pidof udhcpc) $(pidof wpa_supplicant); do kill $p; done   # Wi-Fi off
sleep 2
if /home/E60/tsp2ev --verifier >/dev/null; then
    /home/E60/tsp2ev --fifo /tmp/e60_tsp.fifo 2>>"$LOG" &
    TSP_PID=$!
else
    log "stylet non libre : KOReader sans stylet"; TSP_PID=""
fi
# ... KOReader (reads /tmp/e60_tsp.fifo) ...
# after KOReader, BEFORE relaunch_mainapp:
if [ -n "$TSP_PID" ]; then
    kill -TERM $TSP_PID; i=0
    while kill -0 $TSP_PID 2>/dev/null && [ $i -lt 10 ]; do sleep 1; i=$((i+1)); done
    kill -0 $TSP_PID 2>/dev/null && log "tsp2ev ne s'arrete pas (pas de kill -9)"
fi
relaunch_mainapp
```

Messages: « stylet non libre : KOReader sans stylet » (stylus not free: KOReader without stylus);
« tsp2ev ne s'arrete pas (pas de kill -9) » (tsp2ev does not stop (no kill -9)).

## Points since verified on the device (test C3, 12/22/2026)

All the points below have been confirmed: thread created and stopped cleanly, x/y/pr
ranges and orientation recorded, restarted MainApp takes the stylus back (state A), no other
holder. Original list:
- That BEGIN_PARSER does create `ktouchparserd` synchronously with a tty opened by us alone,
  and that closing our s5p_tsp makes it disappear (tsp2ev displays it: « arrêté (attendu) », stopped (expected)).
- Sampling rate of the digitizer during a motionless press: if it is < 10 Hz, the
  100 ms delay would produce false releases (the t_ms column of --afficher makes this visible).
- Actual ranges of x/y/pr and orientation (corners touched during the test).
- Behavior of MainApp restarted after we have run (expected: identical to after KOReader).
- Absence of any holder other than MainApp/wpa_supplicant/udhcpc (otherwise --verifier shows it and the
  script gives up without killing anything else).

## Differences of the current version (V0) from the notes above

- Event timestamps: `CLOCK_MONOTONIC` (instead of `gettimeofday`), which is what
  KOReader expects for gesture recognition; insensitive to date changes.
- On the KOReader side (`samsunge60/device.lua`): FIFO opened with `O_RDWR|O_NONBLOCK`
  (never EOF if tsp2ev restarts), old events discarded on opening; without a FIFO,
  KOReader starts with the buttons only (`isTouchDevice` disabled).

## `tsp2ev_notes` variant (V1.3)

`src/tsp2ev_notes/tsp2ev_notes.c` derives from `tsp2ev.c` for the Notes application
([notes.md](notes.md)). The safety policy is unchanged. Two options are added, **after** the
FIFO path; without them, the behavior is that of `tsp2ev`:

- `--gomme` (eraser): reports the eraser end of the stylus (non-zero `gomme` field) with `EV_KEY`
  `BTN_TOOL_RUBBER` (0x141) set to 1 or 0, before the contact. A change of end during contact
  first produces a release.
- `--periode MS` (period): wait between two empty reads, from 1 to 50 ms (default 15; Notes uses 5).

```sh
tsp2ev_notes --fifo /tmp/e60_tsp.fifo --gomme --periode 5
```

Status: the eraser is verified by the unit test and the simulated chain `tsp2ev_notes` → `notes_e60`.
On the device, writing goes through this program and works; erasing with the eraser
end is **confirmed** (December 23, 2026, reported by the user). KOReader keeps `tsp2ev`, which ignores the eraser.

Build: `sh src/tsp2ev_notes/build.sh`, expected md5 `adffa0c999b34b6fabb00f63e3451ca1`.
