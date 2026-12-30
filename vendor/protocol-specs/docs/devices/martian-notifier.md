# Martian Notifier (MN200)

> **Status**: Spec Available (untested). Battery, version and clock only
> **Protocol**: Bluetooth Classic (vendor RFCOMM)
> **Manufacturer**: Martian Watches
> **Manufacturer Status**: Shutdown

## Overview

An analog watch from 2014 with a small text strip. The maker is gone and the app was
withdrawn. A client can read the battery and firmware version and set the strip's clock
and date. Showing a notification is not solved yet.

The facts come from
[martian-notifier-toolkit](https://github.com/haise-dev/martian-notifier-toolkit) and
from our own reading of the old app. This project has not tried them on a watch.

Machine-readable spec: `device-specs/devices/martian-notifier.yaml`. Where this page and
the spec disagree, the spec wins.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes, pair once |
| Method | `bt_classic_pairing` |
| Passphrase protection | not_applicable (no network) |
| Confidence | medium (public source; not replayed) |

1. On the watch, press the bottom-left button twice, then choose **Setup**, **Android**,
   **Pair from app**. The light flashes blue.
2. Pair from the computer or phone, and press the top-left button to confirm.

!!! note "Linux"
    In its Android mode the watch also claims to be a keyboard, and BlueZ drops the
    link. Start `bluetoothd` with `-P input`. That also turns off Bluetooth keyboards
    and mice.

## Pairing

| Property | Value |
|----------|-------|
| Pairing required | Yes |
| Bonding | `required` |
| Unpairing | Not recorded |

## Protocol Summary

| Property | Value |
|----------|-------|
| Control profile | Vendor RFCOMM `0000fff0-0000-1000-8000-00805f9b34fb`, channel 1 |
| Socket | Secure (bonded) |
| Dual-mode | Yes. The BLE service is not understood |
| iOS reachable | No |

A frame is `3C`, the message number, `00`, the length, the data and `3E`.

| Message | Data | Answer |
|---------|------|--------|
| `0A` | None | `09` with firmware version and battery percent |
| `36` | None | `36` with the build, such as `10 54` |
| `0C` | None | `03`. Send it to keep the link open |
| `29` | Unix time, 4 bytes, big-endian | `03` |
| `2E` | Month, day | `2E` |

`03` means accepted and `04` refused. An idle link drops after about 20 seconds.

## Hardware notes

- The hands have their own coin cell (377 / SR626SW). USB does not charge it.
- The charging socket is 9 mm deep, so most Micro-USB plugs do not reach.

## References

- [martian-notifier-toolkit](https://github.com/haise-dev/martian-notifier-toolkit)
- Background: `research-notes/martian-watch.md`
