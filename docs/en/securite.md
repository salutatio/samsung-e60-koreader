# Safety rules

*French version: [securite.md](../securite.md) (reference)*

Rules followed throughout the project. They come either from reading the drivers
or from real incidents (marked as such).

## Never

1. **Flash** anything, or touch the u-boot bootloader, the recovery partition
   or the system partitions. The whole project lives in `/home`. In particular,
   `/dev/mmcblk0p7` is the **fallback kernel**; `/dev/mmcblk0p6` (normal kernel) is only read.
2. Put a firmware file (`*.bin` E60/E60K/SNE-60…) on the microSD card or in
   `/home/Firmware_Update`: the e-reader would flash it.
3. Touch the hidden file `$RFS_LOG.LO$` in the internal memory.
4. **Draw on the screen while MainApp is running** (real incident: e-reader frozen,
   battery removal required). Always stop MainApp first.
5. **`kill -9` on `tsp2ev`**: risk of a process blocked in state D and of losing the stylus
   until the restart (see [stylet.md](stylet.md)). Always SIGTERM.
6. Open `/dev/input/s5p_tsp` (or a `/proc/PID/fd/...` that leads to it) while MainApp or its
   children hold it (state A).
7. Use `permarun.sh` during tests: a faulty script would run at every
   startup. Use `customrun.sh` (a single run). `permarun.sh` is only installed once
   the test is validated.
8. Connect USB while a script is writing to `/home` (two writers on the same
   file system).
9. Use `tail -f` in telnet (blocks the session).
10. Start an `e60boot` jump with **v0.3**: it froze the e-reader. With v0.5, the jump
    remains **experimental** (two successful kernel starts): only attempt it if you accept
    that you may have to remove the battery, and follow the procedure in [noyau.md](noyau.md).
11. Copy a **private** SSH key onto the e-reader, or accept a host fingerprint without having
    compared it ([ssh.md](ssh.md)).
12. Expose the e-reader to the Internet (port forwarding in the router): the kernel dates from 2009.
13. Call the `FBIO_EPD_SPI_WRITE_*` ioctls of the screen driver: they **write to the flash memory** of the controller
    and could make the screen permanently unusable ([ecran.md](ecran.md#grays-16-levels-accepted-8-shown)).
14. Restart MainApp while `wpa_supplicant` or `udhcpc` are still running, because they still hold the stylus: stylus lost,
    then risk of state D ([affichage.md](affichage.md#why-quitting-turns-off-wi-fi-and-ssh)).

## Always

- Run startup scripts **in the background** (`setsid nohup … &`, `trap '' HUP`)
  so as never to block `rcS`.
- Check the **md5 checksums** of the copied files before ejecting.
- Restart MainApp at the end of every test (the launcher always does, even after
  an error).
- Keep a way back: `KO_E60_STYLET=0`, and the restart, which puts everything back in
  place (nothing is modified outside `/home`).
- Prefer SSH to telnet. Use the passwordless telnet console only on a trusted
  network, and restart afterwards to close it.
- Keep a fallback before removing telnet: `Custom/telnet.sh` in place, for `E60/TELNET_ON`.

## Remote access

| | Telnet | SSH (V1.4) |
|---|---|---|
| Authentication | none | ed25519 key; no password |
| Encryption | none | yes |
| Privileges | root | root |
| Open | until the restart | 60 min by default, except for open sessions |
| At startup | only with `customrun.sh` or `TELNET_ON` | at every startup with `scripts/ssh/permarun.sh`, unless `E60/SSH_OFF` exists |

- The automatic closing of SSH is verified on the e-reader with a duration reduced to 5 min. Going
  to sleep could suspend the count (deduced from the code, [ssh.md](ssh.md#samsung-settings-that-can-cut-access-earlier)).
- The Samsung interface has a setting that turns Wi-Fi off automatically (« Wi-Fi auto minut Off », Wi-Fi auto-off timer), seen at 30 minutes
  on the e-reader. Keeping it is one more protection: with Wi-Fi off, SSH and telnet are unreachable. Not
  established: whether it counts inactivity or a fixed duration, and its exact effect on an open session.
- USB access is not protected: anyone who connects the e-reader can restore telnet through it.
- If a key is lost or in doubt, remove it (`cle-retirer`, "remove key") after authorizing the new one.

## If the device is stuck

- Direct display: if `arret` answers « afficheur bloque » (viewer stuck), MainApp is deliberately not restarted. Wait a
  little, then remove the battery. If `demarrer` answers « stylet dans un etat douteux » (stylus in a doubtful state),
  restart the e-reader before opening KOReader or Notes. These two cases were only seen in a virtual machine.
- E-reader frozen (buttons and power button without effect): **remove the battery**, then
  restart normally. This happened twice (test pattern with MainApp active, `e60boot`
  v0.3 jump), with no damage observed.
- After an `e60boot` v0.5 jump: first wait 90 s, because the watchdog may restart the
  e-reader by itself. It probably does not cover the whole startup of the second kernel: if there is no
  restart after this delay, remove the battery.
- After any restart, telnet is absent: put `customrun.sh` back, or create `E60/TELNET_ON`
  if `scripts/ssh/permarun.sh` is installed. In the latter case, SSH is started again at every startup.
