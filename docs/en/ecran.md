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

## Grays: 16 levels accepted, 8 shown

The framebuffer has 4 bits per pixel, therefore 16 values. **The device only shows 8**: two neighboring values give the
same gray (0 and 1, 2 and 3… 14 and 15).

<p><img src="../photos/affichage_mire.jpg" alt="Reading test chart displayed on the e-reader: 16 numbered boxes, seen as pairs of the same gray" width="380"></p>

*Page 4 of the [fictitious notebook](../demo/carnet_fictif.pdf), sent by version 2 of the Mac command. Photo of the
e-reader, straightened and cropped.*

| Values | 0, 1 | 2, 3 | 4, 5 | 6, 7 | 8, 9 | 10, 11 | 12, 13 | 14, 15 |
|---|---|---|---|---|---|---|---|---|
| Lightness on the photo, in % of the white of the page | 35 | 44 | 55 | 71.5 | 73 | 87 | 89.5 | 101 |

- **Measured on a single photo**, in daylight: orders of magnitude, not a calibration. The lighting is not
  uniform, hence the 101%.
- Two pairs of pairs are almost identical (6-7 and 8-9, 10-11 and 12-13): about **6 clearly distinct grays** remain.
- Black is not black: about a third of the lightness of white, on this photo.
- **Read in the driver** (`s3c_epd.c`): `nWFGrayLevel = 8`, with the comment "8 for WD Waveform, 16 for WE
  Waveform". The waveform is the sequence of pulses that moves the ink. At startup, the driver selects the WD waveform, with
  8 grays; no call activating the WE waveform was found in this file, and nothing says that it is present on this e-reader.
- In practice: convert images to these 8 grays, with dithering for photos. The files keep 16 values.

### With the Mac command, version 3

The screen still has its 8 grays. The command ([affichage.md](affichage.md#grays-and-readability)) gets the intermediate
tints with a fine grid of two grays. The same page, sent by version 3:

<p><img src="../photos/affichage_mire_v3.jpg" alt="The same test chart sent by version 3: 16 boxes, lighter and lighter" width="380"></p>

| Requested level | 0 | 1 | 2 | 3 | 4 | 5 | 6 | 7 |
|---|---|---|---|---|---|---|---|---|
| Lightness, in % of white | 45.7 | 48.9 | 52.1 | 54.7 | 59.8 | 61.8 | 65.7 | 69.6 |
| **Requested level** | **8** | **9** | **10** | **11** | **12** | **13** | **14** | **15** |
| Lightness, in % of white | 74.1 | 75.5 | 78.8 | 83.3 | 88.5 | 90.6 | 97.1 | 101.1 |

- **Before**: 16 boxes seen as 8 pairs, with two pairs of pairs almost identical. **After**: lightness always increasing,
  from 0 to 15.
- Measured on **a single photo**. The lighting is not that of the first one: **do not compare the percentages** of the two
  tables, only the order of the boxes.
- Still visible: the grid, up close, and thin vertical streaks in the continuous gradient, cause not established.
  These streaks were already there with version 2.

> **Never try to change the waveform.** These ioctls of the driver **write to the flash memory of the screen
> controller**: `FBIO_EPD_SPI_WRITE_INSTRUCTION` (`0x40044032`), `FBIO_EPD_SPI_WRITE_WAVEFORM` (`0x40044033`) and
> `FBIO_EPD_SPI_WRITE_WAVEFORM_WE` (`0x40044034`). A failed or unsuitable write could make the screen
> **permanently unusable**: restarting would not change anything, and no backup of this memory exists
> here. No program in this repository calls them.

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

- `src/epdtest`: `epdtest info` (read only), `epdtest mire` (16 bands, one per value,
  seen in pairs, + eFULL refresh), `epdtest rafraichir` (refresh). C without libc, direct system calls.
- `koreader-port/E60/test_e60.lua`: pure LuaJIT test (diagonal, black block, 16 bars),
  parameters `type`, `erase_flag`, `full|zone`.

## Mandatory rule

**Never draw while MainApp is running.** During the first test of the pattern,
the active MainApp did not redraw the screen, then the e-reader froze (battery
removal required). All the tools assume that MainApp has been stopped beforehand.
