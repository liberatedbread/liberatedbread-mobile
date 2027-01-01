# iSmartGate PRO, LITE and MINI garage door openers

> **Status**: Spec Available (untested)
> **Protocol**: Wi-Fi (HTTP)
> **Manufacturer**: Remsol (iSmartGate)
> **Manufacturer Status**: Active

## Overview

A box that presses the button of a garage door motor and knows from a tilt sensor whether the door is
open. It has a local web API, encrypted with the owner's name and password.

!!! danger "Moving door"
    `activate` presses the button once. Depending on the motor that opens, closes or stops the
    door. Read the state first and never run it unattended.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes |
| Method | `softap_http` |
| Confidence | medium |

**Factory reset** (not tried here):

1. Leave the unit powered on.
2. Press the RESET button with a paperclip for about 10 seconds.
3. Check that the connection and status lights are off.

Clears users and network details. Afterwards it starts in setup mode, which takes about 2 minutes.

## Pairing

Pairing required: No. Security mode: `app_layer`. No pairing. Each call is encrypted with a key made from a user's name and password.

## Protocol Summary

### Find it

The unit broadcasts on UDP port 8005 by itself. The packet has its name, its model and an id.

### Talk to it

Each call is a JSON list such as `["admin","example","info","",""]`, encrypted with AES and sent
as `data` to `/api.php`. The YAML has the key recipe with a worked example. The answer is XML
with one block for each door.

See `device-specs/devices/ismartgate.yaml` for the full machine-readable spec.

## How sure are we?

- **Well supported**: the HTTP call, its encryption and the door call (the vendor app; Home Assistant uses the same local API)
- **Well supported**: the UDP broadcast on port 8005 with its checksum
- **Maybe**: `activate` toggles the relay: it may open, close or stop the door, whatever its state
- **Maybe**: the unit of the sensor voltage value was not traced
- **Maybe**: older Gogogate 2 units have a like API but a different key recipe, not covered here
- **Unknown**: Unit of voltage.
- **Unknown**: What mode and gate change.
- **Not tested**: none of this was run on a device by this project.

## References

- [bdraco/ismartgate](https://github.com/bdraco/ismartgate)
- [Home Assistant Gogogate2 and iSmartGate](https://www.home-assistant.io/integrations/gogogate2/)
- [MINI setup manual](https://setup.ismartgate.com/wp-content/uploads/2022/05/MINI-Setup-Manual-EN.pdf)
