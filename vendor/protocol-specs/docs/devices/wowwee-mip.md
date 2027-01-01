# WowWee MiP

> **Status**: Spec Available (untested)
> **Protocol**: BLE GATT
> **Manufacturer**: WowWee
> **Manufacturer Status**: Active

## Overview

A small robot that balances on two wheels. WowWee published its Bluetooth protocol. Only the original MiP is covered.

**Safety:** MiP does not look for edges or obstacles when an app drives it.

The machine-readable spec is `device-specs/devices/wowwee-mip.yaml`.

## Hardware

| Property | Value |
|----------|-------|
| Commands | `ffe9` in service `ffe5` |
| Replies | `ffe4` in service `ffe0` |
| Scan data | Starts `00 05` |
| Power | 4 x AAA |

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | `ble_direct` |
| Passphrase protection | `not_applicable` (no Wi-Fi) |
| Confidence | Medium |

1. Switch MiP on with the switch on its back.
2. Connect and subscribe to the reply characteristic.
3. Write `79`. The reply gives battery and position.

**Factory reset:** No factory reset was found.

**Rebinding:** Connect again.

## Pairing

| Property | Value |
|----------|-------|
| Pairing required | No |
| Security mode | `none` |
| Bonding | none |
| Confidence | medium |

WowWee's document and SDK connect with no pairing step.

## Protocol Summary

A command is a number and its values, as raw bytes, with no checksum. A reply is
**text**: two hex digits for each byte.

| Command | Meaning |
|---------|---------|
| `77` | Stop |
| `78 drive turn` | Drive; send every 50 ms |
| `71` / `72 speed time` | Forward or back |
| `84 r g b` | Chest light |
| `79` | Status |
| `76 mode` | Game mode |
| `15 volume` | Volume, 0 to 7 |

Example reply: the text `796A06` is status, battery code 6a, position 6.

## How sure are we?

Nothing here was run on our own hardware.

**Well supported**

- Services, most commands and the text replies. WowWee's document and an independent project agree.
- Turn direction (0 is left), the 5 degree turn step, and `8a` for the eye lights. Only WowWee's SDK says otherwise.

**Maybe**

- Reboot and boot check, found only in the SDK.

**Not known**

- The Bluetooth name.
- The unit of the clap delay.
- Formats of the signal strength and module setting services.

## References

- [MiP BLE protocol](https://github.com/WowWeeLabs/MiP-BLE-Protocol)
- [MiP Node.js SDK](https://github.com/WowWeeLabs/MiP-Node.js-SDK)
- [adamgreen/MiP](https://github.com/adamgreen/MiP)
- [MiP-Capi](https://github.com/adamgreen/MiP-Capi)
- [MiP user manual](https://www.theoldrobots.com/images7b/MiP_User_Manual.pdf)
- [WowWee MiP](https://wowwee.com/mip/)
