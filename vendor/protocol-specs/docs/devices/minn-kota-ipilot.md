# Minn Kota i-Pilot Link Trolling Motors

> **Status**: Identify-only (untested)
> **Protocol**: Bluetooth Classic
> **Manufacturer**: Minn Kota (Johnson Outdoors)
> **Manufacturer Status**: Active

## Overview

Electric boat motors with GPS. The phone app links over classic Bluetooth serial. The frame of the messages is known, but not what the commands mean.

!!! warning "Safety"
    This motor moves a boat. Do not send guessed messages to it.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes |
| Method | `bt_classic_pairing` |
| Confidence | medium (not tried by this project) |

Pair the motor in the Bluetooth settings, then open the serial port profile.

1. Press and hold the Pair button on top of the control head. It gives a steady tone.
2. While holding it, scan in the phone's Bluetooth settings and choose the motor. Three longer beeps mean it worked. Let go of the button.
3. Open the serial port profile (1101).

## Pairing

The app lists paired devices only, so pairing comes first.


## Protocol Summary

A request has 12 bytes: `50 01 08 00`, a counter from 0 to 3, `15`, a command code, and five zero bytes.
Replies come in parts that start with `50`, a part type and a length. Type `02` is the last part.

## How sure are we?

The names, the serial profile, the pairing steps and the frame are clear in the apps and manuals.

Not known yet:

- What the command codes and reply data mean.
- Whether newer motors use BLE.

See `device-specs/devices/minn-kota-ipilot.yaml` for the full spec.
