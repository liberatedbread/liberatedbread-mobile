# HOTWIRED / ADDHEAT / Venture Heat Heated Gear

> **Status**: Spec Available (static analysis; untested on hardware)
> **Protocol**: BLE GATT
> **Manufacturer**: MEC Addheat, sold as HOTWIRED (Comoto) and Venture Heat
> **Manufacturer Status**: No third-party support

!!! warning "This controls heat against the skin"

    Start low, keep Off one tap away, and do not use it on anyone who cannot
    feel or react to heat. What the garment does when the Bluetooth link drops
    is not known. Try a new client on a garment nobody is wearing.

## Overview

12 V motorcycle liners, trousers and gloves with a Bluetooth module in each
garment. HOTWIRED 1.1 and ADDHEAT 1.1.7 and 1.1.8 use the same frames.

## Hardware

| Module name | FCC ID | Seen in |
|-------------|--------|---------|
| BT-912 | 2AVJJBT9123CHS | Both apps |
| BT-712 | 2AVJJBT7124CHS | Both apps |
| BT-1100 | 2AVJJBT110040CHS | ADDHEAT only |
| BT-1212 | Not found | ADDHEAT only |

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | `ble_direct` |
| Advertised name | The module name above |
| Passphrase protection | `not_applicable` |
| Confidence | Medium |

**Factory reset**: nothing is stored, so there is nothing to clear.

## Pairing

None. The app uses no bond, key or login, so any device in range can probably
set the heat.

## Protocol Summary

Write to `0000ffb1-0000-1000-8000-00805f9b34fb` and listen on
`0000ffb2-0000-1000-8000-00805f9b34fb`, both in service
`0000ffb0-0000-1000-8000-00805f9b34fb`.

| Frame | Meaning |
|-------|---------|
| `AA 00 00 00 00 00 00 55` | Off |
| `AA 01 05 00 00 00 00 55` | On, level 5 of 10 |
| `CC status level battery temp control` | Status report |

The garment echoes each write. The app sends again after 3 seconds without an
echo, or at once if the echo differs. The low three bits of the battery byte
are a gauge from 0 to 4, in steps of 25%.

The vendor app turns on at level 10, full power. Do not copy that.

Some older modules use `fee2` and `fee1` instead. The apps write to `fee2` but
never enable `fee1`, so its replies are unverified.

## What is not known

- Link-loss behaviour, above all at full power.
- How often the status report arrives, and the temperature byte's unit.
- No firmware image or update path was found.

## References

- [Machine-readable spec](https://github.com/liberatedbread/liberatedbread-protocol-specs/blob/main/device-specs/devices/hotwired-heated-gear.yaml)
- [ADDHEAT app](https://play.google.com/store/apps/details?id=com.anji.mec)
- [Venture Heat Bluetooth gear](https://www.ventureheat.com/pages/bluetooth)
