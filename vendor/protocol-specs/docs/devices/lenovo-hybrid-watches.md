# Lenovo Watch 9 and Watch X

> **Status**: Spec Available (untested)
> **Protocol**: BLE
> **Manufacturer**: Lenovo
> **Manufacturer Status**: Unsupported

## Overview

Watches with real hands that count steps and vibrate. The vendor app is gone
from Google Play in the US. The watch still works without it.

There are two protocols. Community notes call them C007 and C001. The Watch 9
uses C007. Older models use C001.

## Setup and Pairing

Connect, subscribe to `0000a801-0000-1000-8000-00805f9b34fb` and send
`authorize`. The first time, shake the watch or press its button within 60
seconds. Then set the time.

## Protocol

| | C007 | C001 |
|---|---|---|
| Characteristic | `a801` | `a802` |
| Starts with | `23` | `24` |
| Length byte | Total minus 6 | Total minus 3 |
| Checksum | Sum of each byte XOR its position | Sum from byte 3 |

Both checksums keep only the low byte. In a C007 reply, byte 3 is `13` in place
of `31`.

Dates are written so that the hex digits read as the date: 2026 is `26`.

## How sure are we?

**Well supported:** the C007 frame and its checksum, authorize, battery and set
time. They were recorded from a Watch 9 on firmware 0.4.0.

**Maybe:**

- Steps, alerts and the other C007 commands. They were built from the app's rules.
- All of C001, and the Watch X and X Plus. They come from app code only.

**Not known:** the company number in the advert of newer watches.

## References

- [lenovo-watch9-ble](https://github.com/TheArqsz/lenovo-watch9-ble)
- [Gadgetbridge: Lenovo](https://gadgetbridge.org/gadgets/wearables/lenovo/)
- [Spec file](https://github.com/liberatedbread/liberatedbread-protocol-specs/blob/main/device-specs/devices/lenovo-hybrid-watches.yaml)
