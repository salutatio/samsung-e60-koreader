# Screen: `s3c_epd` framebuffer

*French version: [ecran.md](../ecran.md) (reference)*

## Measured characteristics (`epdtest info`)

- `/dev/fb0`, id `s3c_epd`, 600x800, **4 bits/pixel**, `line_length` 300 bytes,
  `smem_len` 240000, visual 0, grayscale 0.
- **Polarity**: byte `0x00` = black, `0xFF` = white (test pattern `epdtest mire`: dark at the top,
  light at the bottom). Identical to KOReader's BB4 format: no inversion.
- **Nibble order**: pixel with an even x coordinate in the **high** nibble (bits 7..4),
  like KOReader's native BB4 (clean 1 px diagonal with `test_e60.lua`).
  → `NIBBLE_SWAP = false` in `framebuffer_s3cepd.lua` (fallback option:
  `KO_E60_NIBBLE_SWAP=1`).

## Refresh: ioctls

The screen only updates on request. Two ioctls were spotted (strace of MainApp),
then decoded in the `drivers/video/samsung/s3c_epd.c` driver (Samsung GPL sources):

| ioctl | Name | Role |
|---|---|---|
| `0x4004405a` = `_IOW('@', 0x5a, 4)` | `FBIO_EPD_LD_UPD_ONE_GO` | refreshes an area; argument = pointer to the structure below. Blocks for ≈ 1.25 s in full mode |
| `0x40044012` = `_IOW('@', 0x12, 4)` | `FBIO_EPD_FB_PM` | power management of the controller (MainApp calls it after "EPD SLEEP!"); **not used** by the port |

Structure (24 bytes, size checked by `assert` in the Lua driver):

```c
struct s3c_epd_control_data_t {
    uint16_t x, y, data_x, data_y, dfmt, width, height;
    uint8_t  erase_flag, buf_index, async_mtd, overlap_check, update_only;
    int      type;   /* 0 eFULL, 1 ePART, 2 ePART_SMOOTH, 3 ePART_FASTEST, 4 ePART_CLEAR */
};
```

`dfmt = 2` (4 bpp). The driver copies the requested area from the `mmap`ed memory of the
framebuffer.

## Mapping to KOReader (`koreader/ffi/framebuffer_s3cepd.lua`)

| KOReader method | type | erase_flag |
|---|---|---|
| `refreshFullImp` | eFULL | 1 (only combination verified by `epdtest`) |
| `refreshFlashPartialImp`, `refreshFlashUIImp` | ePART_CLEAR | 1 |
| `refreshPartialImp`, `refreshUIImp` | ePART | 0 |
| `refreshFastImp`, `refreshA2Imp` | ePART_SMOOTH | 0 |

- Rectangles aligned horizontally to 8 px (2 px = 1 byte at 4 bpp).
- `ePART_FASTEST` (asynchronous) deliberately unused in KOReader (Notes uses it, see below); `async_mtd = 0` (synchronous ioctl).
- The driver inherits from `ffi/framebuffer_linux` (mmap, software rotation handled by KOReader).

## Durations measured with Notes (December 22, 2026)

Recorded by `notes_e60` in `E60/notes.log`, as min / avg / max:

| Notes mode | type, `async_mtd` | ioctl duration | Last point received → end of the ioctl |
|---|---|---|---|
| smooth | `ePART_SMOOTH`, 0 | 276 / 293 / 300 ms (n = 152) | 276 / 346 / 586 ms |
| fast (default) | `ePART_FASTEST`, 1 | 0 / 1 / 23 ms (n = 94) | 0 / 7 / 45 ms |
| full refresh | `eFULL`, 0 | 948 ms | – |

- **Measured**: the time during which the program is blocked. Delay perceived by the user:
  about 0.5 s in smooth mode, "shorter" in fast mode.
- **Not measured**: the physical blackening time. In asynchronous mode, the ioctl returns before
  the display is finished: 1 ms is not a display time.
- **Read in the driver**: `ePART_SMOOTH` and `ePART_FASTEST` use a waveform that only goes toward
  black or white. Notes therefore draws without gray.
- **Hypothesis**: after an erase or an undo, an update can contradict the previous one while it is
  still in progress; hence a catch-up pass after 0.4 s of rest.

## Test tools

- `src/epdtest`: `epdtest info` (read only), `epdtest mire` (16 gray bands +
  eFULL refresh), `epdtest rafraichir` (refresh). C without libc, direct system calls.
- `koreader-port/E60/test_e60.lua`: pure LuaJIT test (diagonal, black block, 16 bars),
  parameters `type`, `erase_flag`, `full|zone`.

## Mandatory rule

**Never draw while MainApp is running.** During the first test of the pattern,
the active MainApp did not redraw the screen, then the e-reader froze (battery
removal required). All the tools assume that MainApp has been stopped beforehand.
