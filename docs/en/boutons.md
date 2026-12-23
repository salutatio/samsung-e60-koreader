# Buttons of the Samsung E60 (SNE-60K)

*French version: [boutons.md](../boutons.md) (reference)*

Recorded on 12/21/2026 with `hexdump /dev/input/event0` (telnet console, firmware 1002.0 + bohwaz mod).

- Device: `/dev/input/event0` — `s3c-keypad` (standard evdev)
- Format: 32-bit `struct input_event` (16 bytes): sec, usec, type, code, value
- Type: `EV_KEY` (1). Values: 1 = press, 2 = hold (repeat), 0 = release
- No `EV_SYN` event emitted after presses

| Button            | Code (dec.) | Code (hex) | Linux name        |
|-------------------|-------------|------------|-------------------|
| Volume +          | 1           | 0x01       | KEY_ESC           |
| Up                | 2           | 0x02       | KEY_1             |
| Back              | 3           | 0x03       | KEY_2             |
| Volume -          | 9           | 0x09       | KEY_8             |
| Enter / OK        | 10          | 0x0a       | KEY_9             |
| Next              | 11          | 0x0b       | KEY_0             |
| Left              | 18          | 0x12       | KEY_E             |
| Prev              | 19          | 0x13       | KEY_R             |
| Menu              | 25          | 0x19       | KEY_P             |
| Right             | 26          | 0x1a       | KEY_LEFTBRACE     |
| Home              | 33          | 0x21       | KEY_F             |
| Down              | 34          | 0x22       | KEY_G             |
| Power             | 150         | 0x96       | KEY_WWW (confirmed: press 1, hold 2, release 0; pressing it puts the device to sleep) |
| ? (not identified) | 17         | 0x11       | KEY_W (only a release was recorded) |

Other information recorded:
- Screen: `/dev/fb0`, `s3c_epd` driver, 600x800, 4 bits/pixel, stride 300 bytes
- Stylus: `/dev/input/s5p_tsp` (char 215,1), proprietary protocol, kernel thread `ktouchparserd`
- Wi-Fi: `eth0` interface created when Wi-Fi is turned on (`dhd` driver, `wpa_supplicant`, `udhcpc`)

## Mapping in KOReader (`koreader/frontend/device/samsunge60/event_map.lua`)

| Button | KOReader key |
|---|---|
| Up / Down / Left / Right | Up / Down / Left / Right |
| Enter / OK | Press |
| Back | Back |
| Menu | Menu |
| Home | Home |
| Next / Prev | RPgFwd / RPgBack |
| Volume - / Volume + | LPgFwd / LPgBack (turn pages too) |
| Power | Power → empty handlers (no sleep in V0) |

KOReader's C input module takes exclusive hold of `/dev/input/event0` (`EVIOCGRAB`).
The buttons do not emit `EV_SYN`; this caused no problem in KOReader (keys validated).
