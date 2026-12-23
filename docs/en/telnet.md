# Telnet console (without flashing)

*French version: [telnet.md](../telnet.md) (reference)*

> Since V1.4, telnet is replaced by **SSH** ([ssh.md](ssh.md)). It is now only used to install
> SSH and as a fallback. This document also describes the startup mechanism, common to both.

## The hook: "bohwaz" modification

The e-reader's firmware (1002.0) already includes the "bohwaz" community
modification. In `/etc/init.d/rcS`, it:

- mounts `devpts` (needed by `telnetd`);
- runs `/home/Custom/permarun.sh` **at every startup** if it exists;
- runs `/home/Custom/customrun.sh` **only once**: it is first renamed
  `customrun-AAAA-MM-JJ-HH-MM-SS.sh` (year-month-day-hour-minute-second), then run (as root).

For telnet, the project uses **only `customrun.sh`** (`permarun.sh` is used for the menu and
for SSH, see [menu.md](menu.md); only exception: `TELNET_ON`, below): if a script causes a problem, it is gone at the
next startup. So **`customrun.sh` must be put back** (over USB) before each
restart where telnet is wanted.

### Where this modification comes from

From the **FoxFirmware v2.1** firmware (2011) of the community project [e60-open](https://code.google.com/archive/p/e60-open), file `E60FR-CP.bin`,
47,559,868 bytes, md5 `73d11c665d959aee4b259a74f5e10656`. The e-reader used here had received it long before.
Verified: the `/etc/init.d/rcS` extracted from this image is identical, line for line, to the one on the e-reader (80 lines,
ignoring blank lines and spacing).

- This firmware is **not provided here**: it contains Samsung programs. The file and the original instructions are in the
  e60-open archive (pages "Firmwaresdisponibles", "UpgradeProcedure" and "RecoveryMode").
- Its authors provide it **at the user's own risk**. A failed or interrupted flash can make the e-reader unusable.
  They advise having the official Samsung firmware ready first, for the rescue mode.
- It is made for the **European** version (the file header is specific to the region).
- **Installing this firmware was not repeated or tested during this project.**
- If the e-reader already runs `customrun.sh`, there is **nothing to flash**.

## The scripts (`scripts/Custom/`)

- `customrun.sh`: starts `telnet.sh` detached (`setsid nohup … &`) and returns
  immediately, so as never to block startup.
- `telnet.sh` (v4): starts `telnetd -l /bin/sh -p 23` on all interfaces (Wi-Fi
  may connect later), monitors it for 60 min (restarts it if it stops),
  records the network state in `/tmp/telnet_info.txt`. It copies itself to `/tmp` and runs from
  there: v3, run from `/home`, kept it busy for 60 min, and the e-reader could
  no longer unmount it to share its USB disk (cause verified on the e-reader).

Processes started from `rcS` receive SIGHUP at the end of `rcS`: hence
`setsid nohup` and `trap '' HUP`.

Checksums: `customrun.sh` `61198f0d2dc0fd6b6f8c502cb8e6bb7a`,
`telnet.sh` `6c118cc5fed164dc7d5a36bc4fb193cf`.

`customrun_ssh.sh` (`973e50431e842e027d03f8b5eef18ce1`), to be copied under the name `customrun.sh`, starts
telnet **and** SSH.

`telnet.sh` does not close telnet after 60 min: only its monitoring ends. The console stays
open until the restart.

## Use

1. Copy the two files into `Custom/` on the e-reader's USB disk.
2. Eject, restart, turn on Wi-Fi in the Samsung interface.
3. From the computer: `telnet <IP_DE_LA_LISEUSE>` (the e-reader's IP address, visible in
   the router).

> **Warning**: root console **without a password**. Use it only on a trusted
> home network. It is gone at the next restart (unless `customrun.sh`
> is put back).

## Bringing telnet back after switching to SSH

With `scripts/ssh/permarun.sh`, telnet is no longer started. To get it back, over USB:

1. create the empty file `E60/TELNET_ON`, eject, restart only once: telnet comes back for that
   startup and the file is deleted (validated on the e-reader);
2. or put `Custom/customrun.sh` back, as above.

Then restart to close telnet again.

## Remarks

- Starting KOReader turns off Wi-Fi, and so cuts the telnet session: the start command
  uses `setsid nohup … &` to survive this cut.
- After KOReader, turn Wi-Fi back on in the Samsung interface: `telnetd` is still running.
- Restarting MainApp by hand also turns off Wi-Fi (observed).
- No `tail -f` in telnet (blocks the session).

## Other access used at the start: recovery mode

The e-reader's recovery mode runs an `additionalcmd.sh` script present on the
microSD card, as root. It was used to collect read-only information at the very
start of the project; it is no longer needed for V0.
