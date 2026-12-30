# Hotronic XLP BT Battery Packs

> **Status**: Spec Available (untested)
> **Protocol**: BLE
> **Manufacturer**: Hotronic (Wintersteiger)
> **Manufacturer Status**: Active

## Overview

Battery packs for heated socks and boot foot warmers. Each foot has its own pack and its own
connection. Packs without BT in the name have no Bluetooth.

Cold feet may not feel a burn. Hotronic says not to use setting 4 for more than three minutes
at a time.

**This heats clothing worn against the body and can burn skin.** Start low, keep Off within one tap,
and do not use it on anyone who cannot feel or react to heat.

What the heater does when the connection is lost is not known, so send Off before disconnecting.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | `ble_direct` |
| Advertised name | `XLP1PHSBT`, `XLP2PHSBT`, `XLP1CFWBT` or `XLP2CFWBT` |
| Confidence | medium (from the vendor's app and manual, not tried) |

Pair each pack once:

1. Take it off the charger and switch it on.
2. Hold the power button for about 10 seconds. The pack goes up to setting 2, seems to switch
   off, and then its lights run from 1 to 4. Let go.
3. Pair with it from the phone or computer. A green light shows for five seconds.

## Pairing

Bluetooth pairing, as above. The app always does this first.

## Protocol Summary

Write one byte to `28f98d73-3410-4b79-913e-15214cabb465`:

| Byte | Setting |
|---|---|
| 0, 1 | Off, standby |
| 2, 3, 4, 5, 6, 7 | 1, 1.5, 2, 2.5, 3, 4 |

Battery percent is a 32-bit float, low byte first, on `91bc6a1f…`. The pack's state is one byte
on `df12aae2…`, and the charger's on `92684354…`. Writing `b1` to `7a3b4021…` flashes the
lights, to tell the packs apart.

Storage mode runs the battery down to 25 percent by heating. Only use it with nobody wearing
the footwear.

See `device-specs/devices/hotronic-xlp-bt.yaml` for the full spec.

## References

- [Hotronic Footwarmer Instructions](https://www.bootdoc-hotronic.com/download/001692/02-Footwarmer-Instructions.pdf)
- [Hotronic Heat App](https://apps.apple.com/us/app/hotronic-heat-app/id1531887749)
