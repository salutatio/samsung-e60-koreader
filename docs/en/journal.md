# Test log (summary)

*French version: [journal.md](../journal.md) (reference)*

One-page summary of the tests of December 21 to 23, 2026 (V0 to V1.4). The complete chronological
log, with raw results, is in the [full log](../journal.md) (in French).

| Steps | Contents | Result |
|---|---|---|
| Exploration, A, B, buttons | device identified, read-only collection, telnet console, button codes | ✅ |
| C1/C2, `epdtest` | screen ioctls decoded, test pattern displayed | ✅, but the e-reader froze because MainApp was active (battery removed) |
| D0 to D3 | KOReader `kindle-legacy` runs from `/home`; keys, exit and return to MainApp | ✅ |
| C3, C3-3 | stylus through `tsp2ev`, then in KOReader | ✅ |
| Date | RTC corrected, date kept after a restart | ✅ |
| V1, V1.1 | boot menu: simulation, one-time test, then permanent; Next, Prev and timeout | ✅ |
| K1 to K4 | kernel sources, own module accepted by the e-reader, `e60boot` in QEMU | ✅ |
| K5 | `e60boot` v0.3 on the e-reader | ✅ check without a jump; ❌ real jump: e-reader frozen, battery removed, no damage observed |
| K6 | v0.4: jump to a test payload and watchdog reset | ✅, ❌ screen preparation |
| K6 | v0.5: same test, then second kernel started from RAM | ✅ (second kernel: 2 out of 2) |
| N1, N2 | Notes on the e-reader, three-choice menu | ✅ (Prev not confirmed in this menu) |
| N3 | notes converted on a Mac | ✅, imperfect recognition |
| S1 | SSH in emulation | ✅ (64 out of 64) |
| S2, S3 | SSH on the e-reader, then at startup without telnet | ✅ (menu display not explicitly noted) |
| S4, S5 | `TELNET_ON` fallback, automatic closing of the SSH port | ✅ (second attempt for S4; duration reduced to 5 min for S5) |
| USB | connections with and without SSH | 4 out of 5 in both cases, no visible difference, small sample |

## Causes found

- **K5 freeze**: the kernel decompressor's `putc()` loops forever when the UART0 FIFO is active;
  v0.5 turns the FIFO off before the jump.
- **USB disk absent**: `telnet.sh` v3, run from `/home`, prevented it from being unmounted (fixed in v4).
  In another case, the e-reader took the Mac for a Samsung charger (`usb_state` = 2).
- **First SSH connection cut**: passphrase entered in more than 60 s; solved with `ssh-add`.

## Reservations

- **Unexplained**, once each: a startup stuck on the full Samsung progress bar; a disk shared by the
  e-reader but not seen by the Mac.
- **Not explicitly confirmed**: eraser end of the stylus, very fast writing without gaps, Prev in the
  three-choice menu.
- **Not measured or not tested**: physical blackening time of the screen, the full 60 min of SSH, the
  effect of the Samsung Wi-Fi and sleep settings on SSH, a modified kernel.
- **Not proven**: that turning off Wi-Fi helps the USB connection.
- Recognition: 7.7% errors on a single 78-character page, with one wrong line reported at a
  confidence of 1.00; the result varies from one reading to the next.

Details: [menu.md](menu.md), [noyau.md](noyau.md), [notes.md](notes.md), [ssh.md](ssh.md),
[usb.md](usb.md).
