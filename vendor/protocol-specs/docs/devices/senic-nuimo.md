# Senic Nuimo Controller

> **Status**: Spec Available (untested)
> **Protocol**: BLE
> **Manufacturer**: Senic GmbH
> **Manufacturer Status**: Unsupported

## Overview

A round, battery-powered dial. It reports turning, pressing, touches, swipes and hand
movements above it, and shows pictures on a 9 × 9 grid of LEDs. Your software decides
what each gesture does. Senic no longer sells it, but it needs no account or server,
and Senic published the protocol in its SDKs.

Senic's later "Nuimo Control" is a different product and is not covered.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | `ble_direct` |
| Advertised name | `Nuimo` |
| Confidence | medium (Senic's own SDKs, not tried) |

Wake it with a press, connect, and subscribe to the inputs you want. Subscribe again
on every connection. No reset was found.

## Pairing

None expected: Senic's own software never asks for a bond. Not checked on a device.

## Protocol Summary

Inputs are under `f29b1525-cb19-40f3-be5c-7241ecb82fd2`:

| Characteristic | Input | Value |
|---|---|---|
| `f29b1529` | Button | 1 pressed, 0 released |
| `f29b1528` | Rotation | Signed 16-bit change, clockwise positive; about 2,850 per turn |
| `f29b1527` | Touch | 0–3 swipe, 4–7 touch, 8–11 long touch |
| `f29b1526` | Hand movement | Direction, then hand height |

The display is `f29b1524` under `f29b1523-cb19-40f3-be5c-7241ecb82fd1` (note the
different ending). Senic's Linux SDK treats that as the older layout and writes to
`f29b152d` under the inputs service instead; use `f29b152d` when it is present. Both
take the same 13 bytes:

| Bytes | Meaning |
|---|---|
| 0–10 | 81 LEDs, left to right and top to bottom, lowest bit first |
| 10, bit `0x10` | Fade from the previous picture |
| 10, bit `0x20` | Show a built-in picture; number 1 is "busy" (seen only for `f29b1524`) |
| 11 | Brightness, 0–255 |
| 12 | How long to show it, in tenths of a second |

Wait for each write to finish before sending the next. If pictures arrive faster than
that, send only the newest.

## Firmware Update

Writing `01` to `f29b152a` restarts the Nuimo in update mode, where it should appear as
`NuimoDFU` with its Bluetooth address plus 1. Avoid it: Senic's update list is offline,
no firmware image has been found, and no way back to normal has been tested.

See `device-specs/devices/senic-nuimo.yaml` for the full spec.

## References

- [nuimo-linux-python](https://github.com/getsenic/nuimo-linux-python) (MIT)
- [nuimo-android](https://github.com/getsenic/nuimo-android) (MIT)
