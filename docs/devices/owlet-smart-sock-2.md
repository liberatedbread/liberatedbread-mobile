# Owlet Smart Sock 2

> **Status**: Spec Available (unverified, listen only)
> **Protocol**: BLE advertisements
> **Manufacturer**: Owlet
> **Manufacturer Status**: Support and cloud for this model ended in 2025

## Overview

The Smart Sock 2 broadcasts heart rate, oxygen level, movement and battery in
its Bluetooth advertisements. A listener needs no connection, no pairing and
no base station. Smart Sock 3 and Dream Sock are not covered.

!!! danger "Not a baby monitor"
    Never rely on this to watch over a baby. The decoder is experimental,
    a missed packet raises no alarm, and the alert bits are not understood.
    Follow safe-sleep advice and speak to a doctor about any concern.

## Hardware

| Property | Value |
|----------|-------|
| Radio | Bluetooth LE |
| Packet | 26 bytes |

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | Passive scan |
| Advertised | No fixed name, UUID or company ID |
| Confidence | medium |

**Factory reset**: unknown. The manual in the research set is for the Smart
Sock 3, so its steps are not repeated here.

## Pairing

None for listening. How the sock pairs with its own base station is unknown.

In setup mode the base station opens its own Wi-Fi network with a name that
starts with `Owlet-`. This comes from the vendor app and was not tested. What is
sent over that network is not known.

## Protocol Summary

Take 26 bytes from manufacturer data or service data. In some packets the
first two bytes stand where the company ID should be, so put them back high
byte first. Accept the packet only if both of these hold:

1. Byte 0 is `02` (in use), `83` or `84` (on the charger).
2. Byte 25 equals `((sum of bytes 0 to 24) mod 257 - 2) mod 257`.

Bytes 2 to 23 hold the values with their bits shuffled. The spec's
`protocol_details.bit_map` lists the position of every bit, lowest bit first.
Show heart rate and oxygen only when `notification` is 0.

Example: `02561e1c0481230005c00396c060124a080228ad6115405106f9` is heart rate
66, oxygen 97, battery 96.

`tests/test_owlet_smart_sock_2_spec.py` decodes the examples with the map in
the spec. The spec binds no entities, because the schema cannot describe
shuffled bits.

See `device-specs/devices/owlet-smart-sock-2.yaml` for the full
machine-readable spec.

## How sure are we?

- **Single source**: everything here comes from one open decoder. Its author
  recovered the bit order from base-station firmware and tested it on live
  packets. This project has not received one.
- **Well supported within that source**: the checksum, heart rate, oxygen and
  battery.
- **Probably**: the temperature scale (half degrees Fahrenheit) and the
  movement bit.
- **Unknown**: the alert bits, the separate notification bits, byte 24 and
  several raw fields. They are listed so that others can work on them.

## References

- [Grravey/owlet-sock-2-sensor](https://github.com/Grravey/owlet-sock-2-sensor)
- [Smart Sock 2 support ended (USA)](https://support.owletcare.com/hc/en-us/articles/34468745952141-Smart-Sock-2-Support-Ended-USA)
