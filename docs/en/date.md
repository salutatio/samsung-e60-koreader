# Date and time: correcting the RTC clock

*French version: [date.md](../date.md) (reference)*

## Symptom

The system date (`date`) was in **2015** after every restart, while
the Samsung interface showed a correct date (set by hand). Inconvenient for the
logs, the files and KOReader's clock.

## Cause

- The hardware clock (RTC) contained a date in 2015.
- Setting the date manually in the Samsung interface **does not change the RTC**:
  MainApp keeps **its own offset** from the system time.

## Fix (once, from telnet)

```sh
date -s "AAAA-MM-JJ HH:MM:SS"   # current UTC time
hwclock -w -u                   # writes the system time to the RTC (in UTC)
```

(`AAAA-MM-JJ` stands for YYYY-MM-DD.)

Verification:

```sh
date; hwclock -r -u; head -n 2 /proc/driver/rtc
```

All three must give the same date and time.

## Side effect

Right after the fix, the Samsung interface showed **January 1, 2000**:
its stored offset (computed from the old 2015 time, i.e. about
11 years) was no longer valid (exact mechanism not verified). **After a restart**,
the Samsung interface shows the right date.

## Result (12/22/2026)

- `hwclock -w -u`: code 0, RTC read back = right date.
- After a restart: `date`, `hwclock` and `/proc/driver/rtc` agree (UTC) → the date
  holds; the Samsung interface shows the right date. **Validated.**

`tsp2ev` timestamps its events with `CLOCK_MONOTONIC`: a date change during
KOReader does not disturb gestures.
