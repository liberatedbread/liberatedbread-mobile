# Tacx smart trainers

> **Status**: Spec Available (untested)
> **Protocol**: BLE
> **Manufacturer**: Garmin (Tacx)
> **Manufacturer Status**: Active

## Overview

Tacx trainers send power and cadence through standard Bluetooth services, so most
cycling software reads them already. The Neo 2 and 2T take their targets on an extra
characteristic, and this page describes those frames.

Machine-readable spec: `device-specs/devices/tacx-smart-trainers.yaml`. Where this page
and the spec disagree, the spec wins.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | `ble_direct` |
| Passphrase protection | not_applicable |
| Confidence | medium |

!!! warning
    Changing the resistance suddenly can make a rider lose balance.

1. Plug the trainer in and turn the pedals.
2. Connect and look for services 1826, 1818 and the one with characteristic 6e40fec3.
3. Subscribe to 2a63.

## Neo control frames

| Bytes | Does |
|-------|------|
| `a4 09 4e 05 31 ff ff ff ff ff LL HH xx` | Target power. The value is watts times 4, `xx` the XOR of the rest |
| `a4 09 4e 05 33 ff ff ff ff LL HH ff xx` | Slope. The value is (percent + 200) times 100 |
| `a4 09 4e 05 30 ff ff ff ff ff ff PP xx` | Basic resistance. The value is percent times 2 |
| `a4 09 4e 05 01 c0 00 ff ff ff ff ff d8` | Start a spin-down calibration |

## How sure are we?

- **Well supported:** the standard services for reading, and the control service and frames of the Neo. The vendor app has them all.
- **Strange:** the open driver ends its slope frame with a sum plus 1. The vendor app and ANT+ use the XOR for every frame, and so does this spec.
- **Not known:** the exact advertised names of the Neo family.

## References

- [qdomyos-zwift Tacx Neo 2
  driver](https://github.com/cagnulein/qdomyos-zwift/tree/afd4f90db35ed7ee29c76a6c19b84de4cf558922/src/devices/tacxneo2):
  Open driver for the Neo 2 and 2T.
- [FortiusANT](https://github.com/WouterJD/FortiusANT): For the older USB and ANT
  trainers, which are not in this spec.
