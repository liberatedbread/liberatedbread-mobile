# Nike Adapt self-lacing shoes

> **Status**: Spec available (untested)
> **Protocol**: BLE
> **Manufacturer**: Nike
> **Manufacturer Status**: Product ended

## Overview

Each shoe is its own Bluetooth device. Nike took the app out of the stores on 6 August 2024. The shoes still work with their buttons, and this protocol can bring back remote lacing, light colours and battery level. Every command needs a login first. A shoe that was reset makes a new key with any client.

## Hardware

| Property | Value |
|----------|-------|
| Models | Adapt BB, BB 2.0, Huarache, Auto Max |
| Radio | Bluetooth LE, one per shoe |

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | Reset the shoe and make a new key |
| Confidence | medium |

**Factory reset**: Clears the settings and the link to the app.
System reset: Hold both buttons for five seconds. Let go when the lights turn red. Press and hold either button. When the lights come on, press the other button three times until they turn green. Do the same on the other shoe.

## Pairing

The login is part of the messages. Client and shoe make a shared key with Diffie-Hellman, then prove they have it with AES. Nike also tells phone users to forget the shoes in the Bluetooth settings after a reset, so the phone may bond as well.

## Protocol Summary

| UUID | Name | Properties |
|------|------|-----------|
| `1a2328af-3d0b-4b04-a2aa-973c239d3904` | **Shoe control** | |
| `226baea6-1543-40c2-8eae-a69b02171b08` | Requests | write |
| `30c4142f-b083-42cf-865a-d5b91801bcd7` | Answers and events | notify |
| `0000180f-0000-1000-8000-00805f9b34fb` | **Battery** | |
| `00002a19-0000-1000-8000-00805f9b34fb` | Battery level | read, notify |

### Commands

| Command | Bytes (hex) | Meaning |
|---------|-------------|---------|
| `tighten_step` | `{sequence} 00 02 00 08 01` | Tighten by a short step. **Advanced.** |
| `loosen_step` | `{sequence} 00 02 00 08 03` | Loosen by a short step. **Advanced.** |
| `loosen_fully` | `{sequence} 00 02 00 08 06` | Loosen all the way. **Advanced.** |
| `auto_lace` | `{sequence} 00 02 00 08 07` | Close to the saved fit. **Advanced.** |
| `stop` | `{sequence} 00 02 00 08 08` | Stop the motor. |
| `set_position` | `{sequence} 03 02 00 08 {position}` | Go to a lace position in percent. **Advanced.** |
| `get_position` | `{sequence} 04 00 00` | Ask for the lace position. |
| `get_preset` | `{sequence} 02 00 00` | Ask for the saved fit. |
| `set_preset` | `{sequence} 01 02 00 08 {position}` | Save a fit in percent. **Advanced.** |
| `get_battery` | `{sequence} 51 00 00` | Ask for the battery level. |
| `identify` | `{sequence} 14 00 00` | Make the shoe show itself. |
| `get_firmware_version` | `{sequence} d6 00 00` | Ask for the running firmware version. |
| `get_light_color` | `{sequence} 83 00 00` | Ask for the light colour. For shoe firmware before 2.1.7. |
| `set_light_color` | `{sequence} 82 08 00 08 {red} 10 {green} 18 {blue} 20 {brightness}` | Set the light colour and brightness. For shoe firmware before 2.1.7. Each colour must be below 128. |

A short request fits in one packet. Tighten one step, as the first packet:

```
80 00 02 00 08 01
|  |  |     +-- protobuf: field 1 = 1
|  |  +-- two body bytes, kind "request"
|  +-- request 0, move
+-- packet 0, last one
```

A packet with bit 6 set is a confirmation, not data. It is `c0` plus the packet counter, then `00`. The app stops when four packets are not confirmed.

The full machine-readable spec is `device-specs/devices/nike-adapt.yaml`.

## How sure are we?

**Well supported** (not run on hardware by us):

- The packet and message layout.
- The request numbers, which carry plain names in the app.
- The reset steps, from Nike.

**Maybes**:

- The login. It was read, not replayed.
- That a percent position is measured from fully open.

**Not known**:

- The body of the answer to request 110 in detail.
- What 4d287912-0ada-45fe-bafd-010eaf817cd3 and 2e0e6143-bcad-4db4-a4f0-7c8224ab5ab7 are for. The app names them and does not use them.
- How fast a client may send.

## References

- [Adapt troubleshooting](https://www.nike.com/help/a/adapt-troubleshooting)
- [Adapt help](https://www.nike.com/help/a/adapt)
