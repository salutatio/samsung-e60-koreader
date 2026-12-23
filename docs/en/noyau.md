# Exploring the kernel (experimental)

*French version: [noyau.md](../noyau.md) (reference)*

> **WARNING: experimental, at your own risk.** A second kernel was started from RAM
> **two times out of two** (`e60boot` v0.5, December 22, 2026).
> An earlier version (v0.3) had **frozen the device**: the **battery had to be
> removed**, with no damage observed. This can happen again. None of this is needed
> to use KOReader or the boot menu.
>
> - **`/dev/mmcblk0p7` contains the fallback kernel: never touch it.**
> - `/dev/mmcblk0p6` (normal kernel) is only **read**, never written.
> - **Nothing is written to the kernel or system partitions**: any normal restart
>   starts the original kernel again.

## Goal

Find out whether another kernel can be started from the Samsung system, entirely in
RAM (in the manner of kexec), without soldering and without flashing anything.

## Summary

| Step | Content | Result |
|---|---|---|
| K1 | diagnosis of the kernel in place (read-only) | ✅ |
| K2 | search for the GPL sources of the Samsung kernel | ✅ |
| K3 | kernel rebuilt, test module `e60_k3` loaded then unloaded on the e-reader | ✅ |
| K4 | `e60boot` module ("second boot") v0.3 validated in QEMU | ✅ 3 tests out of 3 |
| K5a | v0.3 on the e-reader: loading and `check`, **without a jump** | ✅ |
| K5b | v0.3 on the e-reader: jump to a kernel | ❌ e-reader frozen |
| K6b, v0.4 | jump to a test payload, then automatic reset by watchdog | ✅ jump and reset; ❌ screen preparation |
| K6b, v0.5 | same test | ✅ screen included |
| K6c, v0.5 | jump to a kernel | ✅ **second kernel started**, 2 tests out of 2 |

## K1: the kernel in place

- Linux 2.6.29.4 (September 2010, gcc 4.2.2), hardware `SNE-60K`, Cortex-A8.
- Command line:
  `root=/dev/mmcblk0p1 rootfstype=squashfs init=/linuxrc console=ttySAC0,115200 mem=256M`.
- RAM: 0x20000000 to 0x2fffffff. No `/proc/mtd`, `/proc/config.gz` or `/proc/atags`.
- **kexec absent** (`sys_kexec_load` = `sys_ni_syscall`).
- External modules accepted; vermagic `2.6.29.4 mod_unload ARMv7`.

Kernel partitions (headers read on the e-reader):

| Partition | Content | Rule |
|---|---|---|
| `mmcblk0p6` | uImage Linux 2.6.29.4, 1,692,828 bytes including the header: normal kernel, identical to the `kernel.bin` of *e60-open* | read-only |
| `mmcblk0p7` | uImage of 1,162,620 bytes: **fallback kernel** | **never touch it** |

## K2: the sources

Samsung's GPL package can be found, split into patches, in the Google Code archive of the
community project *e60-open*:

- project page: <https://code.google.com/archive/p/e60-open>
- archive (174 MB):
  <https://storage.googleapis.com/google-code-archive-source/v2/code.google.com/e60-open/source-archive.zip>

The patches in `patches/kernel/` apply to a vanilla 2.6.29.4 kernel. Configuration of
the E60: `config_rfs`. Useful points: `CONFIG_KEXEC` and `CONFIG_MODVERSIONS` disabled, machine
`SMDKC100` (number 1826), kernel loaded at 0x20008000, ATAG at 0x20000100. The Wi-Fi (`dhd.ko`) and
the RFS file system are provided only as binaries.

Neither this archive nor the images it contains are included in this repository.

## K3: a self-compiled module is accepted

The kernel was rebuilt: vanilla 2.6.29.4 + the 31 Samsung patches from the `series` list,
with `config_rfs`. The resulting configuration (`auto.conf`) and `Module.symvers` are identical to
Samsung's. Compiler: gcc 13.3 `arm-linux-gnueabi`, which requires a file
`include/linux/compiler-gcc13.h` (which includes `compiler-gcc4.h`) and the `KCFLAGS` options
given in the `Makefile`s.

The [`e60_k3`](../../src/noyau/e60_k3/e60_k3.c) module prints a message when loaded and when
unloaded, nothing else. On the e-reader, `insmod` then `rmmod` succeeded.

```sh
cd src/noyau/e60_k3
make KDIR=/chemin/vers/linux-2.6.29.4
arm-linux-gnueabi-strip --strip-debug e60_k3.ko
```

(`/chemin/vers/` = "/path/to/": replace it with your own path.)

## K4: the `e60boot` module

`e60boot` receives a zImage (and an optional initrd) through `/proc/e60boot/`, prepares everything in
RAM, then turns off the MMU and the caches, copies the image and jumps into it. It is written from
scratch and **does not write to any block device**. Design, parameters, breadcrumbs and risks:
[the module's README.md](../../src/noyau/e60boot/README.md).

v0.3 passed 3 tests out of 3 in QEMU (machine `realview-pb-a8`, vanilla 2.6.29.4 kernel). So did
v0.5, with an additional jump to the test payload
([RESUME.txt](../../src/noyau/e60boot/tests/RESUME.txt)).

**Important limit**: QEMU simulates neither the caches (including the L2), nor the screen, nor the MMC
memory, nor the Wi-Fi of the E60. This test validates the logic of the module, not its behavior on the
real e-reader, as K5b showed.

## K5: v0.3 on the e-reader

**K5a, without a jump: passed.** Module loaded (machine 1826 recognized), kernel from `mmcblk0p6` without its
64-byte header loaded into memory (1,692,764 bytes, crc32 `308aedef`), verdict « PRET » (ready),
`check` passed, `rmmod` correct.

**K5b, real jump: failed.** A single test, on December 22, 2026:

- the e-reader **froze**, the screen keeping the last MainApp image, with no reply to ping;
- the second kernel **never reached `rcS`**: the `customrun.sh` put in place before the jump was
  run only at the next restart;
- after **removing the battery**, normal startup, menu included; clock intact, no
  damage observed.

**Do not use v0.3.**

### Cause of the freeze

The kernel decompressor prints "Uncompressing Linux..." on the serial port before anything else.
In `plat-s3c/include/plat/uncompress.h`, its `putc()` function waits for room in the UART0
FIFO when that FIFO is enabled. But the FIFO size (`fifo_max`) stays at 0, because
`arch_detect_cpu()` is empty for the S5PC100: room never becomes available and the **loop is
endless**.

- At normal startup, the message is printed: the bootloader therefore leaves the FIFO off.
- The first kernel enables it, and nothing turns it off before the jump. UFCON value read on the
  e-reader: `0x51`, so FIFO enabled (bit 0).
- The real `putc()` function of the original kernel, run under `qemu-arm`, never returns with
  this value, and returns with UFCON = 0.

v0.5 turns off the FIFO just before the jump. v0.5 also differs from v0.3 on other points
(screen, watchdog, DMA), and no counter-test with the FIFO left enabled has been done.

## K6: watchdog, breadcrumbs and second kernel

v0.4 added the means to observe a jump and recover from it:

- a **watchdog** armed before the jump, which restarts the e-reader if it hangs;
- **flashes of the blue LED** at each step;
- **breadcrumbs** in the INFORM6 and INFORM7 registers, readable after the restart;
- a **test payload**, which validates the jump without starting a kernel.

### K6b: jump to the test payload

| | v0.4 | v0.5 |
|---|---|---|
| Jump and automatic reset by watchdog | ✅ | ✅ |
| INFORM6 (`0xE0108418`) | `E60B038E` | `E60B018E` |
| INFORM7 (`0xE010841C`) | `04030000` | `14033014` |
| RST_STAT (`0xE0108300`) | 4 (watchdog) | 4 (watchdog) |
| Screen preparation | ❌ code 3 | ✅ code 1 |

The screen needed 20 ms; v0.4 waited only 10 ms.

### K6c: second kernel started

On December 22, 2026, v0.5 restarted from RAM **the e-reader's original kernel**, read back
from `mmcblk0p6` in read-only mode. The startup went all the way to the menu and the Samsung interface.

Proof that it really was the second kernel running:

- `/proc/cmdline` contains `s3c2410_wdt.tmr_atboot=1`, an option given only to the second kernel;
- INFORM6 = `E60B0170`: screen ready, jump to the kernel performed;
- the logo appeared 12 s at most after the flashes, therefore before the watchdog's 30 s;
- the uptime of 238 s matches the time of the jump: no reset since.

Second test, the same day: also passed. The second kernel itself recorded its command line
during its startup (`tmr_atboot=1` present), 3.6 s after it was started. Screen, menu, telnet,
Wi-Fi and USB drive work in it.

<img src="../photos/saut_second_noyau.jpg" alt="Samsung logo and bar drawn on top of the home screen icons" width="420">

During the jump, the second kernel's logo is drawn **on top of** the old image: the kernel
relies on the bootloader to clear the screen, and the jump bypasses it. This is
harmless, and the screen becomes clean again at the next full refresh.

### Limits

- **Only two tests**, both passed.
- **USB**: works. The drive did not appear in the first test, because our `telnet.sh` (v3)
  was keeping `/home` busy; once the script was stopped, it appeared. Fixed in v4 ([telnet.md](telnet.md)). Putting
  the OTG controller to rest before the jump was not the cause.
- **Wi-Fi**: no access point at first, then access restored in the second kernel.
- **Watchdog** probably inactive during part of the second kernel's startup: a hang at
  that moment would force you to remove the battery.
- Only the Samsung kernel itself has been restarted, **not yet a modified kernel**.

### Planned next steps

1. Try a modified kernel.
2. Clear the screen before the jump (cosmetic).

## K6c procedure

> **Risk**: the e-reader may freeze and force you to **remove the battery**. Before you start:
> back up `/home`, charge the battery, and check that the kernel really is the one described in K1.
> Continue only if **every** check gives the expected value.

**1. Compile the module** on the computer (sources prepared as in K3):

```sh
cd src/noyau/e60boot
make e60 E60_KDIR=/chemin/vers/linux-2.6.29.4
# expected: 48db0a70b306e16ce6cde153d3e5b413  out_e60/e60boot.ko
```

**2. Prepare the `customrun_k6c.sh` script.** It disarms the second kernel's watchdog, which otherwise
restarts the e-reader after 30 s, then records the proof and starts telnet:

```sh
#!/bin/sh
echo V > /dev/watchdog
{ date; cat /proc/uptime /proc/cmdline; } > /home/Custom/0_k6c.txt 2>&1
setsid nohup /bin/sh /home/Custom/telnet.sh < /dev/null > /dev/null 2>&1 &
exit 0
```

**3. Copy** `e60boot.ko` and this script to `/home/E60/k6/`, then open a telnet console
([telnet.md](telnet.md)). The following commands are run on the e-reader. Verify the module:

```sh
md5sum /home/E60/k6/e60boot.ko
```

**4. Read the original kernel** (read-only, without its 64-byte header):

```sh
dd if=/dev/mmcblk0p6 of=/tmp/zImage bs=4 skip=16 count=423191
md5sum /tmp/zImage      # expected: eac95e7c77e0edea09e560b2b4832796
```

**5. Load and check, without a jump:**

```sh
insmod /home/E60/k6/e60boot.ko expect_kernel_restart=0xc0051124 expect_mach=1826
cat /tmp/zImage > /proc/e60boot/kernel
cat /proc/cmdline > /proc/e60boot/cmdline
echo clear > /proc/e60boot/breadcrumb
echo 666000 > /sys/devices/system/cpu/cpu0/cpufreq/scaling_setspeed
echo check > /proc/e60boot/go
cat /proc/e60boot/status
```

Expected: crc32 `308aedef`, verdict `PRET` (ready), command line passed on ending with
`s3c2410_wdt.tmr_atboot=1 s3c2410_wdt.tmr_margin=30`, and UART FIFO turned off: `oui` (yes).

**6. Recommended: the test jump first** (K6b), without a kernel. Keep the usual `customrun.sh`
so that you get telnet back afterwards, and use the command from step 8 with the string
`JE-CONFIRME-TEST-LED`. Expected: 1, 2 then 3 flashes, LED steady, 5 flashes, LED steady, then
a restart on its own about 30 s after the jump. Then:

```sh
devmem 0xE0108418       # expected: 0xE60B018E
devmem 0xE0108300       # expected: 0x00000004
```

Then go through steps 4 and 5 again: the restart has cleared the memory.

**7. Put the script in place** of the usual `customrun.sh` (it runs only once):

```sh
cp /home/E60/k6/customrun_k6c.sh /home/Custom/customrun.sh
sync
```

**8. The jump.** MainApp is stopped first; the telnet session is lost:

```sh
kill $(pidof MainApp); killall esd; sleep 5
echo 666000 > /sys/devices/system/cpu/cpu0/cpufreq/scaling_setspeed
sync; sync; sleep 2
printf 'JE-CONFIRME-BOOT-E60' > /proc/e60boot/go
```

| Observation | Meaning |
|---|---|
| 1, 2, 3 flashes, LED steady, then Samsung logo | the second kernel is starting |
| logo, then restart at around 30 s | `customrun.sh` did not disarm the watchdog |
| restart on its own, screen unchanged | hang recovered by the watchdog; read the breadcrumbs |
| nothing after 90 s | hang not covered by the watchdog: **remove the battery** |

**9. Verify**, in the second kernel:

```sh
cat /proc/cmdline       # must contain s3c2410_wdt.tmr_atboot=1
devmem 0xE0108418       # expected: 0xE60B0170
```

To go back to the original kernel: full restart (long press).

## License

The files in `src/noyau/` (modules, test tools, vanilla kernel patch) are under
**GPL-2.0** only, like the Linux kernel: see
[LICENSE.GPL-2.0](../../src/noyau/LICENSE.GPL-2.0). They are works separate from the rest of the repository,
which is under AGPL-3.0.
