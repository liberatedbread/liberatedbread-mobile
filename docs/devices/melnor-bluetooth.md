# Melnor and Eden Bluetooth Water Timers

> **Status**: Spec Available (unverified)
> **Protocol**: BLE
> **Manufacturer**: Melnor; also sold as Eden and EcoAquastar
> **Manufacturer Status**: Active

## Overview

Battery timers that screw onto an outdoor tap and open one, two or four valves. A
phone drives them directly, with no hub, account or cloud.

| Brand | Four valves | Two valves | One valve |
|-------|-------------|------------|-----------|
| Melnor | 93280, 93281 | 93100, 93101 | 93015, 93016 |
| Eden | 25439, 25443 | 25438, 25442 | 25437, 25441 |

**These commands turn on real water.** The timer closes a valve by itself when its
minutes run out.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | `ble_direct` |
| Advertised | Company id 13 followed by the model id, 59 and then 01 to 18 |
| Passphrase protection | not_applicable |
| Confidence | medium |

Close the vendor app first: the timer accepts one connection and stops advertising
while it has one. Connect, set the clock, then read the settings.

**Factory reset**: take out the batteries, then hold the button of valve 1 while
putting them back, until the battery light turns red.

## Pairing

| Property | Value |
|----------|-------|
| Pairing required | No |
| Security mode | `none` |
| Bonding | `none` |
| Confidence | medium |

The four-character PIN is broadcast in the clear and only the vendor app checks it.
It does not protect the timer.

## Protocol Summary

Find characteristics by UUID. All are `0000xxxx-0000-1000-8000-00805f9b34fb`.
Numbers are big-endian. There is no header, checksum or encryption, and nothing
notifies. Arrays always hold four valves, so read, change one and write it all back.

| Characteristic | Use |
|----------------|-----|
| `ec0b` | Water by hand: on or off, minutes, minutes again |
| `ec06` | Valve state and end time |
| `ec0a` | Schedule mode: 0 off, 1 repeat, 2 week days |
| `ec0f` to `ec12` | Schedule of valves 1 to 4 |
| `ec07`, `ec0c` | Rain delay |
| `ec0d` | Eco mode |
| `ec0e`, `ed01` | Soil sensors |
| `ec08` | Battery |
| `ec09` | Clock |
| `ec01`, `ec02` | Last user, app PIN |

The clock counts seconds since 2000-01-01 in local time. 2026-07-01 08:00 is
`31d78580`. `tests/test_melnor_bluetooth_spec.py` checks it.

## How sure are we?

**Well supported.** Battery, watering by hand, valve state, clock and the repeat
schedule. An open library uses them in Home Assistant, and the apps agree.

**From the vendor apps' code only.** Week-day schedules, rain delay, eco mode, soil
sensors and the PIN.

**Maybe.**

- The service UUID is not known. The spec has a stand-in, so never match on it.
- Repeated reads of a schedule probably step through its parts.
- Writing fewer week-day cycles may not delete the old ones.
- The difference between valve states 1 and 2 is not known.
- Positions in the advertisement after the model id are our inference.
- Model ids 5919 to 5929 probably belong to two more brands.

Nothing here has been run against a timer by this project.

See `device-specs/devices/melnor-bluetooth.yaml` for the full spec.

## References

- [vanstinator/melnor-bluetooth](https://github.com/vanstinator/melnor-bluetooth)
- [Home Assistant Melnor Bluetooth integration](https://www.home-assistant.io/integrations/melnor/)
- [Melnor 4-zone Bluetooth water timer](https://www.melnor.com/products/4-zone-bluetooth-water-timer)
