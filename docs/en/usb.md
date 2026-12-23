# USB connection

*French version: [usb.md](../usb.md) (reference)*

The internal memory (`/home`) appears on the computer as a disk, "NO NAME". Sometimes it does
not appear, for example when the e-reader has mistaken the computer for a charger.

## Practical rule

1. **Turn off Wi-Fi** on the e-reader.
2. Plug in the cable **in one firm motion**.
3. If the disk does not appear within 20 s: **unplug, wait 10 s, try again**. Leaving the cable
   plugged in is useless if the e-reader thinks it has seen a Samsung charger.
4. If that is not enough: full restart (hold the power button).

Do not connect while a script is writing to `/home`. Always eject before unplugging.

## What the kernel does

Read in Samsung's GPL sources (`drivers/usb/gadget/mod_usb.c`). On connection, the driver enables
USB and gives the computer **600 ms** to show itself, then chooses a state:

| `usb_state` | Meaning | What follows |
|---|---|---|
| 0 | unplugged | — |
| 1 | computer | observed: `/home` is unmounted, then shared as a disk |
| 2 | Samsung charger | **USB off until unplugged**, with no new attempt |
| 3 | other charger | USB stays active; a few checks follow, every 3 s |

If the computer has not shown itself in time, the state of a pin (GPH1(0)) decides between
states 2 and 3. The state can be read from a console:

```sh
cat /sys/module/mod_usb/parameters/usb_state
```

Observed on the e-reader: a Mac mistaken for a charger (state 2) remained so for more than 2 min, with the cable
plugged in; unplugged and plugged in again, it was recognized (state 1) and the disk was shared.

## Tests with and without SSH

Five connections in each case, results as reported, without automatic recording:

| Series | Disk appeared |
|---|---|
| without SSH or telnet | 4 out of 5 |
| with SSH active | 4 out of 5 |

No visible difference, but the sample is small: it does not prove the absence of any effect. In
emulation, `/home` can be unmounted with SSH active and a session open ([ssh.md](ssh.md)).

## What remains uncertain

- **Role of Wi-Fi**: in use, the first connection succeeds more often with Wi-Fi off. This is plausible,
  **not proven**: one connection also succeeded with Wi-Fi still on.
- **One unexplained case**: the e-reader had unmounted `/home` and was sharing its disk (state 1), but the Mac
  did not see it. The disk came back after a full restart.

Another cause, fixed in V1.2.1: `telnet.sh` v3, run from `/home`, prevented it from being unmounted
([telnet.md](telnet.md)).
