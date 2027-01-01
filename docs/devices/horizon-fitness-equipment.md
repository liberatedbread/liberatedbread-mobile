# Horizon Fitness treadmills and bikes

> **Status**: Spec Available (7.4 AT checked against a recording; untested here)
> **Protocol**: BLE, vendor protocol on older machines, standard FTMS on newer ones
> **Manufacturer**: Horizon Fitness (Johnson Health Tech)
> **Manufacturer Status**: Active

!!! warning
    Some commands move the belt or the deck. Send them only with someone at the
    machine and the safety key on. A Bluetooth stop is not a safety stop.

## Overview

| Machine | Protocol |
|---|---|
| 7.4 AT | Vendor service, proven here |
| 7.8 AT, 7.0 AT | Vendor service, from an open-source app |
| Paragon X | Vendor service with different numbers |
| GR7 bike | A short vendor message or the standard service |
| atZone machines | Standard Fitness Machine service |

Match on the name, which starts with `HORIZON` or `JFTMParagon`. The service
`0000fff0-0000-1000-8000-00805f9b34fb` is used by many unrelated products.

## Setup and Pairing

Connect and subscribe. Hold STOP for 3 seconds to reset the console. The
Bluetooth button on the console is for a heart-rate strap.

The machine sends its stored user profiles to any client. Do not keep them.

## Protocol

Write to `0000fff3-0000-1000-8000-00805f9b34fb` and listen on
`0000fff4-0000-1000-8000-00805f9b34fb`. Long messages arrive in pieces.

| Byte | Meaning |
|---|---|
| 0-1 | `55 aa` |
| 2-3 | Message count |
| 4, 5 | Class and type |
| 6-7 | Body length |
| 8-9 | CRC-16 of the body: polynomial `1021`, start `ffff` |
| 10 on | Body |

Numbers are low byte first. In the workout message (type `12`) speed is at byte
61 in 0.001 mph, and incline is at byte 63 in 0.1%. Commands use 0.1 mph and
0.1%.

| Example | Meaning |
|---|---|
| `55 aa 14 00 03 05 04 00 31 74 00 0b 00 00` | 1.1 mph |
| `55 aa 1e 00 03 06 03 00 6e 11 19 00 00` | 2.5% incline |
| `55 aa 13 00 01 14 00 00 00 00` | Stop |

## How sure are we?

**Well supported (7.4 AT):** the envelope, the checksum, speed, incline, start,
stop and the clock. They fit a recorded workout.

**Maybe:**

- The 7.8 AT, 7.0 AT, Paragon X and GR7. One open-source app supports them. No workout was checked.
- Pause and resume from the client. They come from that app.
- Distance, METs and pace in the workout message. Their units are guesses.
- Two fields, "RPM" and "next incline". Their names do not fit the values that were recorded.
- How much of the opening exchange a client needs.

**Where sources disagree:** type `17` is workout data in one source and a
running-plan setting in another.

## References

- [horizon-74-at-ble](https://github.com/csacca/horizon-74-at-ble)
- [qdomyos-zwift](https://github.com/cagnulein/qdomyos-zwift)
- [Spec file](https://github.com/liberatedbread/liberatedbread-protocol-specs/blob/main/device-specs/devices/horizon-fitness-equipment.yaml)
