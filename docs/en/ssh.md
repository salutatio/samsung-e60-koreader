# SSH access by key (V1.4)

*French version: [ssh.md](../ssh.md) (reference)*

Replaces the telnet console, which has no password. The server is
[Dropbear](https://matt.ucc.asn.au/dropbear/dropbear.html) 2026.95, statically compiled with
[musl](https://musl.libc.org/) 1.2.4. Nothing is flashed: everything is in `/home`, plus a small
folder `/root/ssh_e60` for the keys.

- Connection **by ed25519 key only**; no password is accepted.
- Without a valid authorized key, the server **does not start**.
- Port 22 closes **60 min** after startup; an open session continues.
- The server runs from `/tmp`, so it does not keep `/home` (USB drive) busy.

In this document, `ADRESSE_LISEUSE` (e-reader address) is the address of the e-reader, visible in the router, and "the Mac"
is the computer. On Linux, the USB drive paths, `md5 -q`, `diskutil` and `UseKeychain` differ.

## Files

| File (repository) | On the e-reader | Role |
|---|---|---|
| `koreader-port/E60/ssh.sh` | `/home/E60/ssh.sh` | service and key management |
| `src/ssh/` → `dropbear` | `/home/E60/ssh/dropbear` | server, key generator and `scp` in a single binary, **to be compiled** |
| `scripts/Custom/customrun_ssh.sh` | `/home/Custom/customrun.sh` | first test and **fallback**: telnet and SSH, once only |
| `scripts/Custom/telnet.sh` | `/home/Custom/telnet.sh` | telnet console, unchanged ([telnet.md](telnet.md)) |
| `scripts/ssh/permarun.sh` | `/home/Custom/permarun.sh` | at every startup: menu and SSH, without telnet |
| `scripts/ssh/arreter_telnet.sh` | `/home/E60/arreter_telnet.sh` | stops telnet, from an SSH session only |
| `scripts/ssh/installer.sh` | — | installs the previous two from the Mac, over SSH |

Files created on the e-reader:

- `/root/ssh_e60/`: authorized keys, host key, entropy seed. Never in `/home`, which is visible over USB.
- `/tmp/ssh_info.txt`: log. `/tmp/ssh.sh`: active copy of the script.

## Building dropbear

The two source archives are not in the repository. Put them in `src/ssh/`:

| Expected file | Official site | sha256 |
|---|---|---|
| `musl-1.2.4.tar.gz` | <https://musl.libc.org/releases/musl-1.2.4.tar.gz> | `7a35eae33d5372a7c0da1188de798726f68825513b7ae3ebe97aaaa52114f039` |
| `dropbear-2026.95.tar.gz` | <https://matt.ucc.asn.au/dropbear/dropbear.html> | `6a12cac77d442e024445d2d3fb0537d37b9130aced3f92c4c5172be00deabdb8` |

**Dropbear: the expected archive is not a file you can download as is.** It was taken from the
official GitHub repository, at the version's tag. According to Dropbear's release script,
the site distributes a `.tar.bz2`, whose checksum is necessarily different; the archive that GitHub
generates for the tag has the same content, but not the same checksum. To get the exact file:

```sh
git clone --depth 1 -b DROPBEAR_2026.95 https://github.com/mkj/dropbear /tmp/dropbear
git -C /tmp/dropbear archive --format=tar --prefix=dropbear-2026.95/ DROPBEAR_2026.95 \
  | gzip -9n > src/ssh/dropbear-2026.95.tar.gz
```

This recipe gave the checksum above again (tag at commit
`c83774d6d8271172def0d430af521b4605133e0d`). With another version of `git` or `gzip`, the checksum
could differ for identical content.

**Checks not done**: both official sites were unreachable from the preparation
machine. The musl archive comes from the Ubuntu repository (`musl_1.2.4.orig.tar.gz`); it has not been
compared with the one from musl.libc.org.

Then, with `arm-linux-gnueabi-gcc` 13.3.0 (Ubuntu 24.04), `make` and `patch`:

```sh
sh src/ssh/build.sh
# expected: be3bc4c81570bbaf437cbc4334a63d97  E60/ssh/dropbear
```

The binary is written to `koreader-port/E60/ssh/dropbear` and its checksum is copied into
`ssh.sh` (`MD5_ATTENDU`), which refuses any other binary. With the same compiler, `ssh.sh` stays
unchanged (`76533a00fcf1f37a1b0a30a926626b1c`). With another one, the checksum may change: `build.sh`
reports it, and you must then install the new binary and the new `ssh.sh` together.

`e60.patch` changes Dropbear in three ways:

- a single account, `root`, defined in the program: `/etc/passwd` has no root line on the
  e-reader, and the original Dropbear then refuses the interactive console (according to its code);
- `/tmp` (permissions 1777) is accepted as a parent folder of the keys;
- the programs of a session stop when it is cut off.

`localoptions.h` removes passwords, port forwarding, X11, the agent and SFTP.

## Installation

Prerequisite: the telnet console works ([telnet.md](telnet.md)). It is used to authorize the first
key and to read the fingerprint; it is removed at the end.

### 1. Create the key on the Mac

```sh
ssh-keygen -t ed25519 -C e60 -f ~/.ssh/e60_ed25519
```

Choose a passphrase. The private key (`e60_ed25519`) **never** leaves the Mac; only
`e60_ed25519.pub` is copied.

### 2. Copy over USB

With the e-reader connected ([usb.md](usb.md)), from the root of the repository:

```sh
V="/Volumes/NO NAME"
mkdir -p "$V/E60/ssh" "$V/Custom"
cp koreader-port/E60/ssh.sh "$V/E60/"
cp koreader-port/E60/ssh/dropbear "$V/E60/ssh/"
cp ~/.ssh/e60_ed25519.pub "$V/E60/ssh/mac.pub"
cp scripts/Custom/telnet.sh "$V/Custom/"
cp scripts/Custom/customrun_ssh.sh "$V/Custom/customrun.sh"
find "$V/E60" "$V/Custom" -name '._*' -delete
md5 -q "$V/E60/ssh.sh" "$V/E60/ssh/dropbear" "$V/Custom/customrun.sh" "$V/Custom/telnet.sh"
sync; diskutil eject "$V"
```

Expected checksums, in order:

```
76533a00fcf1f37a1b0a30a926626b1c
be3bc4c81570bbaf437cbc4334a63d97
973e50431e842e027d03f8b5eef18ce1
6c118cc5fed164dc7d5a36bc4fb193cf
```

Restart the e-reader (long press), then turn on Wi-Fi.

### 3. Authorize the key, from telnet

```sh
sh /home/E60/ssh.sh cle-ajouter /home/E60/ssh/mac.pub
sh /home/E60/ssh.sh
cat /tmp/ssh_info.txt
```

The fingerprint displayed by `cle-ajouter` (add key) must be the one given by `ssh-keygen -lf ~/.ssh/e60_ed25519.pub`
on the Mac. A private key file put there by mistake is refused.

### 4. Wait for entropy (first startup only)

The host key is created only once the kernel has gathered enough entropy. **Pressing the buttons**
of the e-reader helps. About **5 min** was observed; the script gives up after
10 min, and you then only need to run it again. The log must show « dropbear lance » (dropbear started).

### 5. Note the e-reader's fingerprint

```sh
sh /tmp/ssh.sh empreinte
```

Note the `SHA256:…` line, to be compared in step 7.

### 6. Short name in `~/.ssh/config`

```
Host e60
  HostName ADRESSE_LISEUSE
  User root
  IdentityFile ~/.ssh/e60_ed25519
  IdentitiesOnly yes
  IgnoreUnknown UseKeychain
  UseKeychain yes
  AddKeysToAgent yes
  HostKeyAlias e60
  HostKeyAlgorithms ssh-ed25519
  StrictHostKeyChecking ask
  PasswordAuthentication no
  KbdInteractiveAuthentication no
  ServerAliveInterval 30
```

`UseKeychain` keeps the passphrase in the macOS keychain. `IgnoreUnknown`, placed before it, avoids
an error with an ssh client that does not know this option. Then `chmod 600 ~/.ssh/config`.

Load the key before the first connection (the e-reader allows only 60 s to authenticate, including
typing the passphrase):

```sh
ssh-add --apple-use-keychain ~/.ssh/e60_ed25519    # on systems other than macOS: ssh-add ~/.ssh/e60_ed25519
```

### 7. First connection

```sh
ssh e60 'uname -a; id -u'
```

Answer `yes` **only** if the fingerprint displayed is the one noted in step 5.

### 8. Make SSH permanent and remove telnet

To be done once SSH is proven. Conditions: the permanent menu is installed
([menu.md](menu.md#phase-2-permanent-menu-after-validating-phase-1)), the cable is unplugged and
Wi-Fi is on.

```sh
zsh scripts/ssh/installer.sh
```

The script verifies the checksums, backs up the old `permarun.sh` to
`~/Documents/E60_permarun_avant`, installs `permarun.sh` (`da896485dd8f4e28f2e022b320857262`) and
`arreter_telnet.sh` (`2ea90eb680f9854d709fd876b744691f`), reads them back, then stops telnet. It stops
without changing anything if the launcher in place is neither the one from phase 2 of the menu
(`092e8397b546e42a89d72afec0cb427d`) nor already the new one.

Keep `Custom/telnet.sh` on the e-reader: it is the fallback. A message from `arreter_telnet.sh` mentions
`APRES_VALIDATION/Custom/permarun.sh`, the old name of `scripts/ssh/permarun.sh`.

## Usage

```sh
ssh e60                              # interactive console; "exit" to leave
ssh e60 'sh /tmp/ssh.sh etat'        # port open, and for how long
scp -O fichier e60:/tmp/             # to the e-reader
scp -O e60:/tmp/ssh_info.txt .       # from the e-reader
```

**`-O` is mandatory**: without it, current `scp` goes through SFTP, which is absent here. Do not copy to
`/home` while the USB cable is connected.

### 60 min duration

- After this time, no new connections; open sessions continue.
- Another duration: write a number of minutes in `E60/ssh/DUREE` (`0` = until power-off).
- Start another 60 min from an open session: `sh /tmp/ssh.sh arret ; sh /tmp/ssh.sh`.
- Without an open session: restart the e-reader.
- To see the closing without waiting an hour:
  `ssh e60 'sh /tmp/ssh.sh arret; sh /tmp/ssh.sh demarrer 5'`, then try again after 6 min.

### Samsung settings that can cut access earlier

In the Settings of the Samsung interface:

| Setting | Effect | Can be disabled |
|---|---|---|
| « Wi-Fi auto minut Off » (Wi-Fi auto-off timer) | automatic Wi-Fi shutdown, seen at **30 minutes** | yes |
| « Mise hors tens. auto » (auto power-off) | automatic power-off | yes |
| « Program. veille » (sleep timer) | goes to sleep, seen at **30 minutes** | no, according to what was observed in the menu |

With Wi-Fi off or the e-reader asleep, SSH may be unreachable even if its 60 min have not elapsed; the
expected symptom is "timed out". For a long session, or to observe the closing at 60 min:

- disable or lengthen the first two settings, or turn Wi-Fi back on just before;
- against sleep, press a button from time to time (effect on its timer **not measured**).

Otherwise, keeping the automatic Wi-Fi shutdown is one more protection. **Not established**: whether this setting
counts inactivity or a fixed duration, and the exact effect of a Wi-Fi cut or of sleep on an open
session.

**Sleep and the 60 min count** (deduced from the code, **not observed on the e-reader**): `ssh.sh` compares
`/proc/uptime` with an end time calculated at startup. According to the 2.6.29.4 kernel sources, this
value does not advance during a real suspend on this e-reader. Sleep would therefore suspend the
count: on wake-up, the port would stay open for the remaining time, that is, more than 60 min after startup
by the clock. If Samsung's sleep does not really suspend the kernel, the count continues normally.

### Keys

```sh
scp -O autre.pub e60:/tmp/ && ssh e60 'sh /tmp/ssh.sh cle-ajouter /tmp/autre.pub'
ssh e60 'sh /tmp/ssh.sh cle-lister'
ssh e60 'sh /tmp/ssh.sh cle-retirer NUMERO'
```

(`cle-ajouter` = add a key, `cle-lister` = list the keys, `cle-retirer NUMERO` = remove key number NUMERO.)

Each computer has its own key. Before removing one, check that the new one works, and keep
a session open during the operation. The last key cannot be removed this way.

### Disabling SSH

Create the empty file `E60/SSH_OFF` on the USB drive, eject, restart. Delete it to re-enable.

## If SSH no longer responds: two fallbacks over USB

1. **`TELNET_ON`**: create the empty file `E60/TELNET_ON`, eject, restart **once only**.
   Telnet comes back for that startup and the file is deleted. `scripts/ssh/permarun.sh` must be in place.
2. **`customrun.sh`**: copy `scripts/Custom/customrun_ssh.sh` under the name `Custom/customrun.sh`,
   eject, restart. Telnet and SSH are started once, without depending on `permarun.sh`.

Telnet then stays open, without a password, until the next restart.

## Troubleshooting

| Message or symptom | Usual cause | What to do |
|---|---|---|
| `Connection refused` | server stopped, or 60 min elapsed | restart the e-reader; at the first startup, wait for entropy |
| `Operation timed out` | USB cable connected, or Wi-Fi off (including through « Wi-Fi auto minut Off » or sleep) | unplug, wake the e-reader, turn Wi-Fi back on; check the address in the router |
| `Timeout before auth` (e-reader log), connection closed | more than 60 s to type the passphrase | load the key with `ssh-add`, then try again |
| `Permission denied (publickey)` | key missing from the agent, or not authorized | `ssh-add -l`, then `ssh-add`; otherwise `cle-lister` from telnet |
| `REMOTE HOST IDENTIFICATION HAS CHANGED` | host key different from the known one | **do not continue**; read the fingerprint again over telnet; if the key really was recreated: `ssh-keygen -R e60` |
| `scp: Connection closed` | `-O` forgotten | `scp -O` |
| « absent ou abime » (missing or damaged) in the log | `dropbear` missing or different from the expected one | copy `dropbear` and `ssh.sh` again, together |

## Limits

- As soon as the key is accepted, access is **root**, without restriction.
- The keys are stored unencrypted in `/root/ssh_e60`. Anyone holding the device can modify it, and USB access
  is enough to start telnet again.
- Kernel from 2009: to be kept to a home network, **never** exposed to the Internet.
- No SFTP, no port forwarding.
- KOReader and Notes turn off Wi-Fi, and therefore SSH; turn it back on afterwards in the Samsung interface. The direct
  display keeps it, but turns it off when you quit ([affichage.md](affichage.md#why-quitting-turns-off-wi-fi-and-ssh)).

## Test status

### On the e-reader (December 22 and 23, 2026)

| Test | Result |
|---|---|
| Without an authorized key: the server refuses to start | ✅ |
| Creation of the host key | ✅ in about 5 min |
| Connection by key, remote command, `scp -O` | ✅ |
| Client without a key: refused | ✅ `Permission denied (publickey)` |
| Interactive console, without a root line in `/etc/passwd` | ✅ |
| Keys kept after a restart | ✅ |
| `permarun.sh` without telnet, after a restart: port 22 open, port 23 closed | ✅ |
| Three-choice menu displayed with this same `permarun.sh` | ✅ |
| `TELNET_ON`: telnet comes back once, file deleted | ✅ on the second test; the first was inconclusive (number of restarts uncertain) |
| Automatic closing of the port, duration reduced to 5 min (`demarrer 5`) | ✅ e-reader reachable, ports 22 and 23 closed |
| Same closing after the usual 60 min | not waited for; only the duration changes |
| Effect of sleep and of the automatic Wi-Fi shutdown | not measured |

### In emulation

`tests/ssh/` starts a vanilla 2.6.29.4 kernel in `qemu-system-arm`, with the e-reader's BusyBox and glibc,
and connects to it with a real OpenSSH client. **64 tests passed out of 64**
([resultats_essais.txt](../../tests/ssh/resultats_essais.txt)), including the closing of the port with a duration
reduced to 1 min. Installer: **9 out of 9**, with a simulated restart, therefore without the real `rcS`
([resultats_installateur.txt](../../tests/ssh/resultats_installateur.txt)).

Not tested: two key exchanges that the test machine's client does not know
(`mlkem768x25519-sha256` and `sntrup761x25519-sha512`).

Not reproduced: Wi-Fi, sleep, the RFS partition (replaced by vfat), USB and the entropy from the buttons
(added by a small program, `ajout_hasard`).

To run them again, you need `qemu-system-arm`, `busybox`, `expect`, `zsh`, Python 3, an OpenSSH client and the
firmware root of **your own** e-reader (not provided; `RACINE` below):

```sh
# kernel: vanilla linux-2.6.29.4, with the two patches and the configuration from the repository
#   src/noyau/e60boot/tests/gcc13_vanilla_2.6.29.4.patch
#   tests/ssh/noyau_essai_reseau.patch
#   tests/ssh/noyau_essai.config  (copy it under the name .config)
sh src/ssh/build.sh
arm-linux-gnueabi-gcc -static -Os -o tests/ssh/ajout_hasard tests/ssh/ajout_hasard.c
sh tests/ssh/construire_initrd.sh RACINE tests/ssh/ajout_hasard /tmp/initrd.gz
mkdir -p /tmp/essais
python3 tests/ssh/essais.py zImage /tmp/initrd.gz /tmp/essais
python3 tests/ssh/essai_installateur.py zImage /tmp/initrd.gz /tmp/essais
```

The tests use local ports 2222 and 2323: only one virtual machine at a time.
`tests/ssh/appels_systeme.py` compares the binary's system calls with the 2.6.29.4 kernel's table.

## Licenses

Dropbear is under an MIT-style license, with parts under other permissive licenses: text in
[src/ssh/LICENSE.dropbear](../../src/ssh/LICENSE.dropbear). musl is under the MIT license:
[src/ssh/LICENSE.musl](../../src/ssh/LICENSE.musl). Anyone distributing the binary must include these texts with it.
`e60.patch` follows Dropbear's license. `tests/ssh/noyau_essai_reseau.patch` modifies the Linux kernel: GPL-2.0.
