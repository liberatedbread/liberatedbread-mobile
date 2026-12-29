# HAPIfork (Hapilabs) — Research Notes

## What it is
HAPIfork (Hapilabs, Paris; Kickstarter 2013, shipped Oct 2013, $99): the
"connected fork" that times bites ("fork servings"), vibrates + lights an LED
when you eat too fast, and syncs meal stats to a phone app over **Bluetooth 4.0
(BLE)** or micro-USB (Engadget hands-on 2013-04-17; EDN teardown notes ARM
Cortex-M0, 3.7 V LiPo, capacitive detection).

## Why it's abandoned
- Hapilabs effectively vanished after ~2015; website/social dead, no successor
  products. (Company history: Engadget/EDN coverage ends 2013-2015; founder
  Fabrice Boutain moved on.)
- soft112 listing: "this app was removed from Google Play"; no alternate APK
  mirrored there. (https://hapifork.soft112.com/hapifork-alternatives.html)
- Note: the fork's core haptic feedback is **autonomous** — it vibrates without
  any app. BLE only syncs statistics to the (dead) cloud dashboard/app.

## Local BLE feasibility
Good, on paper. The link is a plain serial service and the command set is known
(see Prior art), so reading meal stats and changing the bite interval should be
simple GATT work. The value is still modest, because the behavior feedback never
needed the app. Include if a unit is cheap/available.

## Prior art (found 2026-12-27)
- [AnxaRHQ/lightWEIGHT-with-HAPIfork-Android](https://github.com/AnxaRHQ/lightWEIGHT-with-HAPIfork-Android)
  looks like the original source of a Hapilabs companion app: it calls Hapilabs' own
  servers (last change 2017-09-19). **It has no licence**, so treat it like a decompiled
  vendor app: take facts from it, never code or names.
- What it shows, not tested on a fork:
  - Scan: the advertised name contains `hapifork`, in any case.
  - Link: Nordic UART service `6e400001-b5a3-f393-e0a9-e50e24dcca9e`, write
    `6e400002-...`, notify `6e400003-...`.
  - Frames: `55 <cmd> <len> <data> <checksum>` to the fork and
    `aa <cmd> <len> <data> <checksum>` back. `<len>` is the number of data bytes plus one,
    so a plain read of the meal log is `55 01 01 57`. The checksum is the low byte of the
    sum of every byte before it. Multi-byte values are little-endian.

| Command | Read | Set |
|---------|------|-----|
| Meal log | `01` (log), `06` (log table) | `1d` (erase) |
| Device info | `02` | `03` |
| Clock | `04` | `05` |
| Working mode | `07` | `08` |
| Alert interval and vibration strength | `09` | `0a` |
| Battery full, empty and low thresholds | `0b` | `0c` |
| Touch sensitivity | `0d` | `0e` |
| Vibration on or off | `0f` | `10` |
| Motion sensor, side A and side B | `11`, `13` | `12`, `14` |
| Bluetooth advertising time | `15` | `16` |
| Log space warning level | `17` | `18` |
| Timeout | `19` | `1a` |
| Repeated-touch filter | `1b` | `1c` |

## APK
- The app above is `com.hapilabs.lightweight`, version 1.0 (11). The repository
  above holds a release build, SHA-256
  `58eda194e569821cdcf1bf05c291b80de5325f62e0c8a77bb6ad89b4ac85c340`. Hapilabs' own
  consumer app is still missing:
- Package id unknown; apkeep/apk-pure misses for all guesses
  (`com.hapilabs.hapifork`, `com.hapifork`, `com.hapilabs.hapi`,
  `com.hapilabs.hapiforkapp`) on 2026-08-03. App removed from Play.
- **Treat the consumer APK as unfetchable.** The facts above should make it unnecessary.

## Open questions
1. When the fork is connectable: always, or only after a button press?
2. Meal log record format (also possible via USB mass-storage/serial).
3. Whether the command table above matches the firmware on retail forks.

## Safety
LOW (utensil; health-coaching claims only).
