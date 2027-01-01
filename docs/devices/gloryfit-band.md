# GloryFit Watches

> **Status**: Spec Available (untested)
> **Protocol**: BLE
> **Manufacturer**: Various

## Overview

Low-cost watches for the GloryFit app, such as the GRV FC1 and the Parsonver FF2.
A client can set the clock and read battery, steps, heart rate and oxygen
history.

## Initial Setup

Connect, subscribe to `33f2` and `34f2`, and send the time.

**Factory reset**: use the watch menu. The steps were not recorded.

## Protocol Summary

Short messages go to `33f1` in service `55ff`. Long ones go to `34f1` in service
`56ff`. A reply starts with the number of its command. Steps for `eb 02 fa` come back on
`33f2`. A history ends with a check byte: the XOR of all rows without the command number.

| Bytes | Effect |
|-------|--------|
| `a3` and date, time | Set the clock |
| `a2` | Read the battery |
| `b2 fa` | Steps (FC1) |
| `eb 02 fa` | Steps (FF2) |

## How sure are we?

- **Seen in captures**: the services, the clock, the firmware text and the step
  records. In each hour the running and walking steps add up to the total.
- **Maybe**: battery in percent, distance, calories and oxygen.
- **Kospet Tank M2**: a public capture shows the same services and messages. It has
  three more services that nobody has explained.
- **Unknown**: how other watches of this family behave.

## References

- [Gadgetbridge issue 5505](https://codeberg.org/Freeyourgadget/Gadgetbridge/issues/5505)
- [Gadgetbridge issue 6531](https://codeberg.org/Freeyourgadget/Gadgetbridge/issues/6531)

See `device-specs/devices/gloryfit-band.yaml` for the full spec.
