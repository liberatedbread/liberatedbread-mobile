# ProGlow Motorcycle LED

> **Status**: Spec available
> **Protocol**: BLE
> **Manufacturer**: ProGlow

## Overview

ProGlow Bluetooth motorcycle LED lighting controller.

Machine-readable spec: `device-specs/devices/proglow-motorcycle-led.yaml`.

It is sold by Custom Dynamics, and the same app and commands run its Magical
Wizards controllers. Nothing here has been tried on hardware.

## Finding it

The controller advertises as `Multi_LED`, not "ProGLOW". Service `0x1000` is not
enough to recognise it: phones and headphones, AirPods included, list that number too.

Its manufacturer data says which model it is. Offsets include the 2-byte company ID.

| Byte | Meaning |
|---|---|
| 6 | Firmware version |
| 7 | Model: 0 Magical Wizards, 1 ProGLOW LEDs, 2 Magical Wizards 2, 3 ProGLOW LEDs 2 |
| 8 | 1 if already paired to a phone |

Models 2 and 3 have extra motion commands that are not mapped yet.

## Password

The vendor app makes up a six-byte password for each controller and keeps it on
the phone. There is no default. A wrong one is answered with `4D 09 01`.

## Moving to a new phone

Disconnect the blue battery-monitor wire, then touch it to battery positive
until the lights flash and cycle colours. The vendor's current article says 15
touches; the 2022 manuals say 5. Follow the manual that came with the unit.

Turning the power off and on only drops the connection. It does not clear the pairing.
