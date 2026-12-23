# Hardware and system of the Samsung E60

*French version: [materiel.md](../materiel.md) (reference)*

Facts recorded on the device (telnet console, recovery mode, USB) or read in Samsung's GPL
sources. Deduced points are marked as such.

## Hardware

| Item | Value |
|---|---|
| Model | Samsung E60, `SNE-60K` board (2010) |
| Processor | Samsung S5PC100, ARM Cortex-A8 (ARMv7, **vfp** and **neon**) |
| RAM | 256 MB (≈ 130 MB free while KOReader is running) |
| Screen | 6" e-ink, 600x800, 4 bits/pixel (16 values, but 8 grays shown, see [ecran.md](ecran.md#grays-16-levels-accepted-8-shown)), `/dev/fb0`, `s3c_epd` driver |
| Buttons | `/dev/input/event0`, `s3c-keypad` (standard evdev) |
| Stylus | Hanwang digitizer on `/dev/ttySAC2` + `/dev/input/s5p_tsp` (char 215,1) |
| Wi-Fi | Murata module (Broadcom, `dhd` driver), `eth0` interface |
| Audio / power | WM8960 / MAX8698 |
| USB | Samsung `04E8:2053`, "File-backed Storage Gadget" (seen as a disk); connection detection: [usb.md](usb.md) |
| Clock | hardware RTC (`/proc/driver/rtc`, `hwclock`) |
| Blue LED | GPJ1(0), also controlled by `/proc/power_led` |

### Registers useful for exploring the kernel

Read on the e-reader with `devmem` (see [noyau.md](noyau.md)):

| Register | Address | Reading |
|---|---|---|
| UFCON of UART0 | 0xEC000008 | `0x51`: FIFO active (bit 0) under the Samsung kernel |
| INFORM6 / INFORM7 | 0xE0108418 / 0xE010841C | not used by the Samsung kernel; INFORM6 verified as preserved after a software reset, both read back after a watchdog reset |
| RST_STAT | 0xE0108300 | 4 after a watchdog reset, 8 after a software reset (8 also read before it: this value is not specific to it) |
| GPJ1DAT | 0xE0300224 | bit 0 = blue LED (1 = on) |

## Software

| Item | Value |
|---|---|
| Kernel | Linux **2.6.29.4**, compiled by Samsung (gcc 4.2.2), **EABI only** (`CONFIG_AEABI=y`, no OABI) |
| C library | glibc **2.6.1** (`ld-2.6.1.so`) |
| Shell | BusyBox 1.14 (`ash`): `sleep` in whole seconds, no safe `tail -f` in telnet |
| Samsung interface | `MainApp -qws` (Qt Embedded 4.5.1), in `/usr/local/Trolltech/QtEmbedded-4.5.1-arm/bin`, started by `/etc/init.d/rcS`, **not restarted automatically** if it stops |
| Watchdog | present but not used by Samsung (stopping MainApp does not restart the e-reader); `e60boot` uses it, 32 s at most |
| Firmware | 1002.0 with the "bohwaz" modification (runs `/home/Custom/customrun.sh` once, `permarun.sh` at every startup) |

## Partitions and mounts

- Main system: read-only squashfs (`/dev/mmcblk0p1`).
- `/home`: RFS partition (`/dev/mmcblk0p2`), **this is the disk seen over USB**; programs
  can be run from it. FAT-type file system: **no symbolic links**
  (the KOReader `kindle-legacy` package contains none).
- `/root`: RFS partition (`/dev/mmcblk0p3`); contains in particular `touch_type.conf`.
- `/dev/mmcblk0p6`: normal kernel (read only); `/dev/mmcblk0p7`: **fallback** kernel,
  **never touch it**.
- `/tmp`: 64 MB tmpfs.
- microSD card: `/mnt/sd` (vfat).

## Why KOReader `kindle-legacy`

The `kindle-legacy` package (Kindle 2/3/DX) is built with GLIBC_2.5 symbols
at most (`bincheck` check in KOReader's continuous integration). The E60's glibc
2.6.1 satisfies it, and the Cortex-A8 runs ARMv6/EABI code: **no
recompilation of KOReader was necessary**, only Lua was added.

## Why the original kernel is kept

Study done at the start of the project: the S5PC100 left mainline Linux after 3.16 and the
E60 board was never integrated into it; several parts (Wi-Fi, RFS file system)
are only provided as binaries. A recent kernel would require a heavy port and, to
test it without risk, access to the serial console (soldering). **Out of scope** for this
"no soldering" project.

A limited and experimental exploration (starting a second kernel from RAM, without
flashing) is described in [noyau.md](noyau.md); the original kernel was restarted this way
once.
