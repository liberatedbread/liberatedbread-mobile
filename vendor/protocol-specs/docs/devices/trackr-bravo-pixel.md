# TrackR bravo and pixel

> **Status**: Spec Available (untested)
> **Protocol**: Bluetooth LE (standard alert and battery services)
> **Manufacturer**: TrackR, Inc. (later Adero)
> **Manufacturer Status**: Shut down. Support ended on 2021-08-15

## Overview

Coin-shaped item finders. A phone can ring the tag and read its battery with standard
Bluetooth services, so the tags still work without the vendor. The crowd-finding service is
gone.

Machine-readable spec: `device-specs/devices/trackr-bravo-pixel.yaml`. Where this page and the
spec disagree, the spec wins.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | Connect over Bluetooth LE |
| Found by | The exact name `tkr`, or service `0f3e`. Service `1802` alone is not enough |
| Confidence | medium |

Press the button on the tag to wake it. The pixel beeps and its blue light blinks. Connect,
wait half a second, then look for services.

**Factory reset**: unknown.

## Pairing

Two sources disagree. The pixel guide tells the user to accept a pairing prompt. A community
client rings the tag without pairing. Try without first.

## Protocol Summary

| Service | Characteristic | Use |
|---------|----------------|-----|
| `1802` Immediate Alert | `2a06` | Write `02` to ring, `00` to stop. `01` also rings a pixel |
| `1803` Link Loss | `2a06` | Write `01` to sound the tag when the link drops, `00` for quiet |
| `180f` Battery | `2a19` | Battery in percent. Not on every tag |
| `180a` Device Information | `2a26` | Firmware version, as text |

### The button on the tag

The tag rings the phone by writing to an Immediate Alert service that **the phone hosts**. A
client that wants the button must run a small GATT server with service `1802` and
characteristic `2a06`. Any value but 0 means start, and 0 means stop.

## How sure are we?

**Well supported**: the ring, link-loss and battery values. They are in the vendor app, and a
community client rings a pixel the same way.

**Maybe**:

- Writing `03` to the alert probably makes the tag forget the phone. The effect is not known.
- The value the tag sends when its button is pressed was not seen.
- The bravo cell is probably a CR1616. The pixel uses a CR2016.
- The app also knows a UART-style service. It probably belongs to another product.

## References

- [TrackR pixel user guide](https://fccid.io/SQW-U15-C0252/User-Manual/Users-Manual-3194610)
- [trackr-finder](https://github.com/kennethchoe/trackr-finder)
- [TrackR Web Bluetooth API](https://github.com/danielweidman/TrackR-Web-Bluetooth-API)
- [Teardown](https://diystuff.nl/embedded/trackr-bravo-teardown/)
