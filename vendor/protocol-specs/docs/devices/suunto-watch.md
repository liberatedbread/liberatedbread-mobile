# Suunto Watches (Ambit, Traverse, Spartan and newer)

> **Status**: Identify-only (untested)
> **Protocol**: USB (known) and Bluetooth Low Energy (names and numbers only)
> **Manufacturer**: Suunto
> **Manufacturer Status**: Active

## Overview

Two separate interfaces.

- **USB**, for the Ambit, Ambit2, Ambit3 and Traverse. The protocol is known from
  [openambit](https://github.com/openambitproject/openambit). It can set the clock and read
  the battery, settings and training logs.
- **Bluetooth**, for the Ambit3 and later. Only the names and service numbers are known. A
  client can recognise a watch and no more.

Machine-readable spec: `device-specs/devices/suunto-watch.yaml`. Where this page and the spec
disagree, the spec wins.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No for USB. Pair once for Bluetooth |
| Method | `ble_direct` |
| Passphrase protection | not_applicable (no network) |
| Confidence | medium (vendor manuals) |

For the official app:

1. On an Ambit3 open the options menu, then **PAIR**, then **MOBILEAPP**. On newer watches
   turn on **Settings**, **Connectivity**, **Discovery**.
2. Tap the watch in the app, then **PAIR**, and type the code the watch shows.

## Pairing

| Property | Value |
|----------|-------|
| Pairing required | Yes, for Bluetooth |
| Bonding | `required` |
| Unpairing | Newer watches: **Forget** in the Connectivity menu |

## Protocol Summary

### USB

Vendor id `1493`. Reports are 64 bytes. The first one holds the command (big-endian), a
sequence number, the data length and up to 42 bytes of data. More reports carry 54 bytes each.
Each report has two CRC-16 checksums, and the second starts from the first one's value.

| Command | Use |
|---------|-----|
| `0000` | Model, serial number and versions. Send it first |
| `0302`, then `0300` | Set the date, then the time |
| `0306` | Battery percent |
| `0B00` | Settings |
| `0B06`, `0B07`, `0B0A`, `0B0B` | Count and step through the logs |
| `0B17` | Read memory |

!!! warning
    `0B04` erases all routes. `0B01`, `0B05`, `0B16`, `0B18`, `0B1B` and `1101` change the
    watch.

### Bluetooth

| Watches | Service | Who offers it |
|---------|---------|---------------|
| Ambit3, Traverse | `98ae7120-e62e-11e3-badd-0002a5d5c51b` | The phone |
| Newer | `61353090-8231-49cc-b57a-886370740041` | The watch |

## How sure are we?

**Well supported:** the USB reports and checksums. They match 3,669 reports in two public
captures. The commands come from openambit's code. The Bluetooth names and service numbers come
from the app's code.

**Maybe:**

- Which watches use which Bluetooth service, above all the EON and D5 dive computers.
- USB command `0B1B`. openambit itself calls it a guess.

**Not known:** every Bluetooth message, and USB on the Spartan and newer.

## References

- [openambit](https://github.com/openambitproject/openambit)
- [openambit2](https://github.com/YannChemin/openambit2)
- [Ambit3 Peak user guide](https://ns.suunto.com/Manuals/Ambit3_Peak/Userguides/Suunto_Ambit3_Peak_UserGuide_EN.pdf)
