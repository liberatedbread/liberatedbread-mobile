# Sole fitness machines

> **Status**: Spec Available (untested)
> **Protocol**: BLE
> **Manufacturer**: Sole Fitness (Dyaco)
> **Manufacturer Status**: Active

## Overview

Sole treadmills, bikes and ellipticals send speed, cadence and heart rate over
Bluetooth. Newer ones use the standard fitness service. Older ones use a serial service
with short frames that start with `5b` and end with `5d`.

Machine-readable spec: `device-specs/devices/sole-fitness-equipment.yaml`. Where this
page and the spec disagree, the spec wins.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | `ble_direct` |
| Passphrase protection | not_applicable |
| Confidence | medium |

!!! warning
    Do not change speed or incline from a distance. The safety key of a treadmill
    must always work.

1. Switch the machine on and disconnect other apps.
2. Connect and look for service 1826, then for 49535343.
3. With 1826, subscribe to the data of the machine: 2acd treadmill, 2ad2 bike, 2ace
   elliptical.
4. With 49535343, send the start sequence from the spec first. The console sends no readings before it.

## Which service means what

| Service | Machine |
|---------|---------|
| `1826` | Newer, standard fitness data |
| `4b480001-…` | Newer, North Pole serial frames |
| `49535343-fe7d-…` | Older, frames from `5b` to `5d` |

A North Pole frame is `14 01 N command data checksum`. The checksum is the XOR of
everything before it. The machine sends on `4b480002` and listens on `4b480003`.

On the older service, `5b 02 13 level 5d` sets the resistance of an LCR bike. The level is
one lower than on the console. No other bike is known to take it.

## How sure are we?

- **Well supported:** the standard fitness service on newer machines, and the frame and checksum of the North Pole service.
- **From open drivers that people use:** the older frames. Each layout was read on one or two models, so check yours.
- **Maybe:** the speed of an old F80 is probably in miles per hour.
- **Not known:** what the verify characteristic of the newer service is for.

## References

- [qdomyos-zwift Sole bike
  driver](https://github.com/cagnulein/qdomyos-zwift/tree/afd4f90db35ed7ee29c76a6c19b84de4cf558922/src/devices/solebike):
  Older bikes. Drivers for ellipticals and the F80 are beside it.
- [Sole manuals](https://www.soletreadmills.com/pages/service-and-manuals): The maker's
  list of manuals.
