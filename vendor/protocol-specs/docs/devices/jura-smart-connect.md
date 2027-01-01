# JURA Smart Connect

> **Status**: Identify-only, source-derived, untested
> **Protocol**: BLE GATT
> **Manufacturer**: JURA (active)

## Overview

A plug-in Bluetooth module for JURA coffee machines. A local client can read alerts and counters and start drinks without an account.

The spec is identify-only because each message is coded with a key that the module advertises. A client needs a short routine for that. The spec and this page give all of it.

The machine-readable spec is [`jura-smart-connect.yaml`](https://github.com/liberatedbread/liberatedbread-protocol-specs/blob/main/device-specs/devices/jura-smart-connect.yaml).

## Initial setup and pairing

| Property | Value |
|---|---|
| Setup required | No. Plug the module into the service port |
| Found by | Name containing `BlueFrog` |
| Pairing | No Bluetooth bond. Optional 4-digit PIN, off as delivered |
| Connections | One, within about 3 m |
| Stay connected | Heartbeat at least every 10 seconds |

**Factory reset**: the J.O.E. instructions describe one. What it clears was not recorded.

## Safety

Starting a drink pours at once. The firmware command leaves the module waiting for an
update. Do not send either by accident.

## The coding

The key is the first byte of the manufacturer data. Two 16-entry tables and a running count
change each half-byte. The same routine codes and decodes. After decoding, the first byte
must equal the key.

| Key | Plain | Coded | Meaning |
|---|---|---|---|
| `2a` | `2a 7f 80` | `77 65 6d` | Heartbeat |
| `2a` | `2a 01` | `77 e0` | Lock the front panel |
| `2a` | `2a 00` | `77 e1` | Unlock it |

## Characteristics

All are `5a40xxxx-ab2e-2548-c435-08c300000710`.

| Number | Use |
|---|---|
| `1524` | Status bits |
| `1525` | Start a drink |
| `1527` | Progress |
| `1529` | Heartbeat, PIN and settings |
| `1530` | Front panel lock |
| `1531` | Versions, plain text |
| `1533` / `1534` | Counters: request / data |

Status bit *i* is in byte `1 + i // 8`, mask `0x80 >> (i % 8)`. Examples: 1 fill water,
2 empty grounds, 10 no beans, 13 coffee ready, 33 descale.

A drink is 16 bytes: key, product, 0, strength, water in 5 mL steps, 0, 0, temperature, 0,
1, five zeros, key.

## How sure are we?

**Well supported**: the coding, the heartbeat, the status bits and the counters. Two open
clients and the vendor app agree.

**Maybe**:

- Drink bytes beyond strength, water and temperature, the stop command (`47 ff`) and the
  progress layout. They were read from the app and never tried.
- PIN, settings and restart. Also read from the app and never tried.
- The longer advertisement. The app and one client use different offsets.
- Which serial characteristic sends and which receives.

The C++ project disagrees with itself on when counters are ready. The app settles it: a
reply that starts `0e` is not ready.

## References

- [protocol-bt-cpp](https://github.com/Jutta-Proto/protocol-bt-cpp)
- [Jura-Python-BT](https://github.com/franfrancisco9/Jura-Python-BT)
- [J.O.E. compatibility](https://www2.jura.com/en/professional/accessories/JOE/Compatibility)
