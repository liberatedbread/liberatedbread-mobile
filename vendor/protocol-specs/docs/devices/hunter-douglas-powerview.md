# Hunter Douglas PowerView Gen 3 Shades (Bluetooth)

> **Status**: Spec Available (untested)
> **Protocol**: BLE
> **Manufacturer**: Hunter Douglas

## Overview

PowerView Generation 3 shades can be read from their advertisement: position,
motion, battery and power source. They can also be moved over Bluetooth. Once a
shade belongs to a home, commands need that home's key. Hubs and gateways are on
their own page, [hunter-douglas-powerview-hub](hunter-douglas-powerview-hub.md).

## Initial Setup

Nothing is needed to read the advertisement. To move a shade, check the key
number first. If it is 0, send commands in the clear. Otherwise you need the
home key, which the PowerView app and the gateway hold.

**Factory reset**: not recorded.

## Protocol Summary

The shade advertises `0000fdc1-0000-1000-8000-00805f9b34fb`. Commands go to `cafe1001-c0ff-ee01-8000-a110ca7ab1e0`,
and replies come back on the same characteristic.

A command is: group, command, sequence number, data length, data.

| Command | Group, command | Data |
|---------|----------------|------|
| Move | 247, 1 | two rails, light, tilt (u16 each), speed (u8) |
| Stop | 247, 184 | none |
| Jog | 247, 17 | count |
| Run scene | 247, 186 | scene number u16 |
| Power status | 255, 222 | none |

Rails run from 0 to 10000 but tilt only from 0 to 100. 32768 means leave alone. With a home key, the
whole frame is encrypted with AES-128 counter mode, starting at zero.

The advertisement layout is in the spec under `payload_formats`.

## How sure are we?

- **Read in the app's code**: frame, commands, encryption and advertisement.
- **Maybe**: that 10000 is fully open on every type.
- **Unknown**: how to get a home key without the app or a gateway.
- We have not moved a shade.

## References

- [patman15/hdpv_ble](https://github.com/patman15/hdpv_ble)
- [sander76/aio-powerview-api](https://github.com/sander76/aio-powerview-api)
- [jlaur/hdpowerview-doc](https://github.com/jlaur/hdpowerview-doc)
- [Home Assistant: Hunter Douglas PowerView](https://www.home-assistant.io/integrations/hunterdouglas_powerview/)

See `device-specs/devices/hunter-douglas-powerview.yaml` for the full spec.
