# FanLamp Pro and LampSmart Pro ceiling lights

> **Status**: Spec Available (untested)
> **Protocol**: BLE adverts sent by the client
> **Manufacturer**: Various (Jingyuan apps)
> **Manufacturer Status**: Active

## Overview

Cheap ceiling lights and fan lights that take commands from Bluetooth adverts. The phone
advertises the command and the lamp obeys. There is no connection and no answer, so an app can
only remember what it sent.

A fan can start to turn without warning. Keep hands and ladders away.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | `ble_direct` |
| Found by scanning | No, the lamp is silent |
| Key | An ID that the client makes up and keeps |
| Confidence | medium (not tried by this project) |

Make up an ID. Switch the lamp off and on at the wall and send the pair command within about 5
seconds. The lamp blinks.

## Pairing

The lamp learns the sender ID. This is not Bluetooth pairing.

## Protocol Summary

There are three versions of the frame. All are 26 bytes and scrambled. Version 1 starts with `77
f8`, versions 2 and 3 with `f0 08`.

| Command | Code |
|---|---|
| Light on, off | `10`, `11` |
| Cold and warm white | `21` |
| Color | `22` |
| Fan speed | `31` |
| Fan direction | `15` |
| Pair | `28` |
| All off | `6f` |

The spec gives both checksums, the scrambling and one test packet for versions 1 and 2. It also
lists the first bytes of nine other lamp families.

See `device-specs/devices/fanlamp-ble-adv.yaml` for the full spec.

## How sure are we?

The frames come from one open project that many people use. We decoded its test packets with the
rules in the spec. The checksums and a version 3 signature fit. We did not try a lamp.

## References

- [ha-ble-adv](https://github.com/NicoIIT/ha-ble-adv)
- [esphome-components by aronsky](https://github.com/aronsky/esphome-components)
- [Controlling BLE ceiling light with HA](https://community.home-assistant.io/t/controlling-ble-ceiling-light-with-ha/520612)
