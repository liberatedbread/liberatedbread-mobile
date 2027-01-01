# Kinetic inRide / Smart Control

> **Status**: Spec Available (from app code; untested)
> **Protocol**: BLE, standard FTMS on inRide 3, vendor services on the rest
> **Manufacturer**: Kinetic by Kurt
> **Manufacturer Status**: Unsupported

## Overview

Kinetic's sensors and trainers look alike but do not talk alike.

| Product | How to tell | Protocol |
|---|---|---|
| inRide 3 | Green | Standard Fitness Machine, `00001826-0000-1000-8000-00805f9b34fb` |
| inRide 2 | Black | `e9410100-b434-446b-b5cc-36592fc4c724`, scrambled |
| inRide 1 | Black, "Powered By Wahoo" on the back | Not covered |
| Smart Control, R1 | Trainer that changes resistance | `e9410200-b434-446b-b5cc-36592fc4c724`, scrambled |

An inRide sensor only measures. It cannot change resistance.

## Setup and Pairing

Pedal to wake the sensor. Connect from the app and do not pair it in the
phone's Bluetooth settings. If an inRide 3 stops responding, take the battery
out, put it in upside down, then put it back the right way.

## inRide 2

Subscribe to `e9410101-b434-446b-b5cc-36592fc4c724`. Each packet is 20 bytes,
shuffled and masked. The spec has the four tables and a worked example. After
decoding:

| Bytes | Meaning |
|---|---|
| 0 | State (bits 4-5) and last result (low four bits) |
| 4-7, 8 | Time in 1/32768 s, and roller count |
| 14-15 | Raw cadence |
| 16-19 | Last spindown time in 1/32768 s |

Speed is count × 19974.826517 / time, in km/h. The sensor does not send power.
The app estimates it from speed and spindown time, and the spec gives that
formula.

Commands go to `e9410102-b434-446b-b5cc-36592fc4c724`. They start with two
bytes picked from the sensor's own System ID.

## Smart Control

Numbers are high byte first. The last byte of each packet is a seed, and the
rest is masked with a running CRC-8.

| Plain command | Meaning |
|---|---|
| `00 00 <watts>` | Hold a target power |
| `00 01 <0-9>` | Act like a fluid trainer |
| `00 02 <0-65535>` | Fixed resistance |
| `00 03 …` | Simulate a hill |
| `03 01` / `03 00` | Start or stop a spindown test |

Resistance changes at once. Use small steps with a rider on the bike. A
spindown test replaces the stored value and changes later power readings.

## How sure are we?

**Well supported:** the services, both transforms, the field positions and the
commands for inRide 2 and Smart Control. All are read from the app's code. No
recording from a real device was available to check them against.

**Maybe:**

- Which fields an inRide 3 sends, and whether it accepts control writes.
- The unit of wind speed in the simulation command.
- Everything about the third service, `e9410300-b434-446b-b5cc-36592fc4c724`.
  The app's own code for it looks broken.
- Setting the inRide 2 spindown time directly. The app never does it.

## References

- [Which generation sensor do I have?](https://www.kurtkinetic.com/support-sub/hc/en-us/articles/360008888632-Which-generation-inRide-sensor-do-I-have-)
- [inRide 3 installation guide](https://fccid.io/2AO8MT2005/User-Manual/User-Manual-3836771.pdf)
- [Spec file](https://github.com/liberatedbread/liberatedbread-protocol-specs/blob/main/device-specs/devices/kinetic-inride.yaml)
