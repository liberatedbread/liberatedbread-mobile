# JBL headphones and earbuds

> **Status**: Spec Available (untested)
> **Protocol**: BLE
> **Manufacturer**: Harman (JBL)
> **Manufacturer Status**: Active

## Overview

The JBL Headphones app controls a headset over Bluetooth LE while the music plays over normal
Bluetooth. A client can read the battery of both buds and the case, and change noise cancelling
and the equalizer.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | `ble_direct` |
| Confidence | low |

**Factory reset**: Live 770NC: hold volume up and down together for 5 seconds. Tour Pro 2: tap an
earbud twice, then hold it for 5 seconds. Other models differ.

## Pairing

Pairing required: No. Security mode: `unknown`. The app opens this service without asking for a bond. Not checked on a headset.

## Protocol Summary

| UUID | Name | Properties |
|------|------|-----------|
| `65786365-6c70-6f69-6e74-2e636f6d0000` | Control | service |
| `65786365-6c70-6f69-6e74-2e636f6d0002` | To the headset | write, write without response |
| `65786365-6c70-6f69-6e74-2e636f6d0001` | From the headset | notify |
| `65786365-6c70-6f69-6e74-2e636f6d0003` | Raw data | not recorded |

### Frame

`aa`, command, length, data. There is no checksum and no login.

- `aa 25 01 00` asks for the battery.
- `aa 31 01 01` turns noise cancelling on. Newer models take `aa 91 07 10 01 01 02 00 03 00`.
- `aa 11 00` asks for name, model number, battery and firmware.

See `device-specs/devices/jbl-headphones.yaml` for the full machine-readable spec.

## How sure are we?

- **Well supported**: the service, the aa frame and the command numbers
- **Well supported**: the order of bytes in the battery and device info answers
- **Maybe**: which model takes which command: the app supports dozens and picks by product number, which is not listed here
- **Maybe**: the product and brand check in the advertisement may also match other Harman products, such as PartyBox speakers, which use the same service
- **Unknown**: Product number to model name.
- **Not tested**: none of this was run on a device by this project.
