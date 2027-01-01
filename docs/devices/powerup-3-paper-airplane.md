# PowerUp 3.0 Smartphone Controlled Paper Airplane

> **Status**: Spec Available (untested)
> **Protocol**: Bluetooth Low Energy
> **Manufacturer**: TailorToys (POWERUP Toys)
> **Manufacturer Status**: Active

## Overview

A motor, a rudder and a battery that clip onto a paper airplane. A client sets the motor
speed and the rudder, and reads the battery and the charging state.

Machine-readable spec: `device-specs/devices/powerup-3-paper-airplane.yaml`. Where this page and the spec
disagree, the spec wins.

## Hardware

| Product | Covered |
|---------|---------|
| PowerUp 3.0 | Yes |
| POWERUP 4.0 | No. It has another app, and its protocol is not known |

| Light | Meaning |
|-------|---------|
| Slow flashing | Looking for a phone |
| Fast flashing | Charging, or updating the firmware |
| Double flashing | Connected |
| Off | Battery empty |

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | Switch on and connect |
| Confidence | medium |

**Factory reset**: there is none in the user guide.

**Rebinding to a new network**: does not apply. The module uses no network.

## Pairing

None. Connect without pairing.

## Protocol

The service is `86c3810e-f171-40d9-a117-26b300768cd6`. The characteristics differ in the
second group.

| Characteristic | Use | Value |
|----------------|-----|-------|
| `86c3810e-0010-…` | Motor | 0 to 254, 0 is off |
| `86c3810e-0021-…` | Rudder | −126 to 126, left or right: see below |
| `86c3810e-0040-…` | Charging | 0 is no. Can notify |
| `2a19` | Battery | percent |

Set the motor and the rudder to 0 right after you connect. The motor spins a propeller, so
keep hands and hair away. If the connection is lost, the motor stops and the rudder goes
straight, says the user guide.

A brand-new module does not have the flight service. PowerUp's app has to connect once and
update it first.

## How sure are we?

**Well supported**: the maker published the app source, and a MicroPython example uses the
same numbers.

**Maybe**:

- An older profile with service `75b64e51-f181-…` is in the source. It is probably
  the factory test service of a new module.
- The hacker guide says a negative rudder value is left. The app and the MicroPython
  example both use positive for left. Test on the ground.
- The firmware update is probably Texas Instruments' usual one. The app we read does not
  use it.

We have not tried one.

## References

- [PowerUp documentation](https://www.poweruptoys.com/pages/documentation)
- [App source](https://github.com/TailorToys/app-powerup-android)
- [SmartLink library](https://github.com/TobyRich/lib-smartlink-android)
- [MicroPython example](https://github.com/micropython/micropython/blob/f96cd97824d6b037593a27a8a39709ccb8df538b/ports/nrf/examples/powerup.py)
