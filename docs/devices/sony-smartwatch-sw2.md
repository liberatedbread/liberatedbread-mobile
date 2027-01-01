# Sony SmartWatch 2 (SW2)

> **Status**: Identify-only (untested)
> **Protocol**: Bluetooth Classic (vendor RFCOMM)
> **Manufacturer**: Sony
> **Manufacturer Status**: Unsupported

## Overview

A square colour watch from 2013 that shows what the phone sends. The facts here come from
reading Sony's app. No one has checked them on a watch, and there is no capture.

Showing text is not solved. This covers the SW2 only, not the first SmartWatch or SmartWatch 3.

!!! danger "Sony's app can erase the watch by itself"
    When a watch says it holds another phone's data, the app answers with a factory reset.
    Message 20 with any byte other than zero may erase the watch.

Machine-readable spec: `device-specs/devices/sony-smartwatch-sw2.yaml`. Where this page and the spec
disagree, the spec wins.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes, pair once |
| Method | `bt_classic_pairing` |
| Passphrase protection | not_applicable (no network) |
| Confidence | medium (vendor guide) |

1. Hold the power button to turn the watch on.
2. Choose **SmartWatch 2** in the phone's Bluetooth list, or touch the phone to the watch if it
   has NFC.

**Factory reset:** on the watch open **Settings**, choose **Reset SmartWatch** and confirm. This
deletes all personal data.

## Pairing

| Property | Value |
|----------|-------|
| Pairing required | Yes |
| Bonding | Unknown |
| Unpairing | Not recorded |

## Protocol Summary

| Service | Who offers it |
|---------|---------------|
| `8e780523-3c51-11e1-8d8d-001cc4d601d8` | The watch. The phone connects |
| `8e780522-3c51-11e1-8d8d-001cc4d601d8` | The phone. The watch connects |

A message is its total length, its number, an id and the data. The first three are 4 bytes each,
little-endian. Messages over 512 bytes are cut into pieces.

| Number | Use |
|--------|-----|
| 20 | Ask about old data. Keep the data at zero |
| 4 | Version |
| 22, 133 | Time and time zone, in ms |
| 9, 10 | Yes and no answers |
| 129 | Vibrate: on, off, repeats |
| 106 | Control the screen |
| 110 | Pop up a notification the watch already has |
| 18, 114, 115, 116 | Battery, keys, touches and swipes from the watch |

## How sure are we?

**Well supported** (read from the code that builds the messages): the service numbers, the
header, the long-message pieces, and the time, version and vibration layouts.

**Maybe:**

- Vibration times are probably in milliseconds.
- The notification layout. It points at text and picture resources whose format is not known.
- What the key number in a touch or swipe message means.
- Whether the watch needs a bond.

## References

- [SmartWatch 2 user guide](https://www-support-downloads.sonymobile.com/sw2/userguide_EN_SW2_5.pdf)
