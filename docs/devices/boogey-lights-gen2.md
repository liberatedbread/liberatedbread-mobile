# Boogey Lights GEN2 LED Controllers

> **Status**: Spec Available (untested)
> **Protocol**: BLE
> **Manufacturer**: Boogey Inc. (Boogey Lights)
> **Manufacturer Status**: Active

## Overview

12 V LED strip controllers for motorcycles, RVs and trucks, sold since June 2023. The model on
the controller has `G2` in it. Older ones are [GEN1](boogey-lights-gen1.md) and use another
protocol.

The lights' state cannot be read back.

!!! warning "Lights on a vehicle"
    Do not change the lights while riding or driving. Strobe effects can trigger seizures.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | `ble_direct` |
| Confidence | medium (not tried here) |

1. Close the vendor's app. The controller takes one connection at a time.
2. Connect to the controller. Its name starts with `BLE#`.
3. Turn on notifications on `0000ffe2` and send the password check. The factory password is `AAAA`.

## Pairing

No Bluetooth pairing. The password is part of the protocol. To clear it, hold RESET on the
controller for 7 seconds. That also unpairs the RF remote.

## Protocol Summary

Service `0000ffe0`. Write to `0000fff5`, listen on `0000ffe2`.

`24 6c 79 40 01`, command, length, payload, `00 00 00 00`, XOR of everything before it, `71 21`

| Command | Payload |
|---|---|
| `01` RGB | zone, effect, number of colours, speed, brightness, three RGB colours |
| `02` White | zone, effect, mix, brightness, speed |
| `11` Timer | action, time now, end of countdown, daily on and off times |
| `12` Power | output and on/off, then four zeros |
| `13` Password | new, old |

Speed and brightness swap places between `01` and `02`. Split long frames into 20-byte writes
and leave about 300 ms between frames.

## How sure are we?

- **Good:** the RGB, power and password frames. The vendor's app and an independent client agree,
  and that client's author uses it with a dual-zone controller.
- **From the app only:** the white output, the timer, and changing the password.
- **Maybe:** colour rotation, and cancelling the timer with zeros for the time.
- **Weak:** recognising the controller. Other products use names starting with `BLE#`.

See `device-specs/devices/boogey-lights-gen2.yaml` for the full spec.
