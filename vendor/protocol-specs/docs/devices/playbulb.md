# MIPOW PLAYBULB

> **Status**: Spec Available (untested)
> **Protocol**: BLE
> **Manufacturer**: MIPOW
> **Manufacturer Status**: Active

## Overview

Bulbs, candles, garden lights and strips with Bluetooth Low Energy. There is no hub, no
account and no internet. Most colour models work the same way: write four bytes for white,
red, green and blue.

Machine-readable spec: `device-specs/devices/playbulb.yaml`. Where this page and the spec
disagree, the spec wins.

## Hardware

| Model | Support |
|-------|---------|
| BTL200 Rainbow, BTL201 Smart, BTL203 Spot Mesh | Run by the author of an open client |
| BTL300 and BTL305 Candle, BTL505 String | Confirmed by users of open clients |
| BTL100C Color, BTL301W Sphere, BTL400 Garden, BTL501 Comet | Separate smaller clients or the vendor app |
| BTL202 Reflector, BTL601 Solar | Likely |
| BTL100, the first one | Brightness only, in 20 steps |
| SphereMax, Candle Pro, TriArt, Oval, Floor | Unknown |

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | Connect directly |
| Confidence | high |

Switch the lamp on, close the vendor app and connect.

**Factory reset**: write `03` to `fffd`. It clears the timers and the name.

**Rebinding**: nothing ties a lamp to a phone.

## Pairing

None. Anyone nearby can control the light. Some models have a PIN, but anyone can read it
from `fff7`, and only the vendor app respects it.

## Finding a lamp

Look for names that start with `PLAYBULB` or `MIPOW`. Then read the model at `2a25`, such as
`BTL201`. Despite its official meaning, this is not a serial number.

Each family has its own service number, such as `ff02` for Candle and `ff06` for Smart. The
characteristics are the same. Look for them by UUID and never by handle.

## Characteristics

| UUID | Use | Bytes |
|------|-----|-------|
| `fffc` | Colour | white, red, green, blue. All zeros is off |
| `fffb` | Effect | white, red, green, blue, mode, repetitions, delay, pause |
| `2a39` | Brightness of a BTL100 | `01` and 0 to 20 |
| `fffe`, `fff8` | Four timers and their colours | See the spec |
| `fff9` | Random mode | See the spec |
| `2a19` | Battery | Percent |

Effect modes: 0 flash, 1 pulse, 2 colour jumps, 3 smooth colours, 4 candle, 255 none. To stop
an effect, write a colour.

!!! warning "Mesh mode"
    Writing to `fff5` hands the lamp to a separate mesh app, which is gone from Google Play.
    There may be no easy way back.

## How sure are we?

**Well supported**, from the vendor app and clients that ran on real lamps: colour, effects,
battery and the model number.

**Maybe**:

- Timers count from 0 in the vendor app and in two open clients, and from 1 in one set of written notes.
- The unit of the effect delay differs by effect. It was measured on one BTL201.
- We don't know whether the newer products use these bytes.
- We can't explain the notifications at `2a37`.

## References

- [mipow-bulbs](https://github.com/Heckie75/mipow-bulbs)
- [hassio-mipow](https://github.com/D3M80L/hassio-mipow)
- [MIPOW on the Android app](https://www.mipow.com/blogs/news/android-playbulb-x-app)
