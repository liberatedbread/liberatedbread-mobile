# LifeSpan treadmills and desk bikes

> **Status**: Spec Available (untested)
> **Protocol**: BLE
> **Manufacturer**: LifeSpan Fitness
> **Manufacturer Status**: Active

## Overview

Walking-desk treadmills and desk bikes. A client asks for speed, steps, distance, calories and
time one at a time. Every message is 5 bytes and every answer starts `a1 aa`.

An answer does not say which question it belongs to. Ask one thing, wait, then ask the next.

!!! warning "Motor commands"
    Start, stop and speed come from an open-source client. They move the belt.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | `ble_direct` |
| Confidence | low |

**Factory reset**: No reset steps were found.

## Pairing

Press the Bluetooth button on the console first. No pairing is seen in the captures. Security mode: `none`.

## Protocol Summary

| UUID | Name | Properties |
|------|------|-----------|
| `0000fff0-0000-1000-8000-00805f9b34fb` | Console | service |
| `0000fff2-0000-1000-8000-00805f9b34fb` | Questions and commands | write |
| `0000fff1-0000-1000-8000-00805f9b34fb` | Answers | notify |

### Distance

The open client divides the distance by 10. In one capture the numbers fit dividing by 100 and
not by 10. Compare with the console before you rely on it.

See `device-specs/devices/lifespan-fitness-equipment.yaml` for the full machine-readable spec.

## How sure are we?

- **Well supported**: the questions and the raw answers for speed, steps, time and state (seen in two captures)
- **Maybe**: distance: the open client divides by 10, but one capture with the speed known fits dividing by 100
- **Maybe**: speed and distance follow the unit set on the console; the unit is not in the answer
- **Maybe**: start, stop and set speed come from the open client only
- **Unknown**: The console models in the captures, apart from one name.
- **Unknown**: Meaning of questions 81 and 86.
- **Not tested**: none of this was run on a device by this project.

## References

- [qdomyos-zwift](https://github.com/cagnulein/qdomyos-zwift)
- [qdomyos-zwift issue 1689](https://github.com/cagnulein/qdomyos-zwift/issues/1689)
