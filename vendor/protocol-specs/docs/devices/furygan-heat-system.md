# Furygan Fury Heat System Gloves

> **Status**: Spec Available (untested)
> **Protocol**: BLE
> **Manufacturer**: Furygan (electronics by Lucie Labs)
> **Manufacturer Status**: Active

## Overview

Heated motorcycle gloves. Each glove is its own Bluetooth device and commands go to both.
Super Boost works only when they are plugged into the motorcycle.

!!! warning "Heat against the body"
    Start low and choose the level with the wearer. Turn the heat off before disconnecting,
    and do not use it on anyone who cannot feel or react to heat.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | `ble_direct` |
| Confidence | medium (from the vendor's app, not tried) |

Fit charged batteries, press the button on each glove until the blue LED flashes, then
connect and run the opening exchange.

## Pairing

The client chooses a two-byte pairing ID and sends it when it opens the session. The app
ignores gloves that carry someone else's ID until they are unpaired from the first app.

## Protocol Summary

Service `d973f2e0-b19e-11e2-9e96-0800200c9a66`. Write to `d973f2e1`, listen on `d973f2e2`. Every
packet is a counter byte, a message number and data.

| Message | Meaning |
|---|---|
| `00 <token> <pairing ID>` | Open the session; the token comes from the advertised serial |
| `01` from the glove, answered with `02` | Session open |
| `30 <0–5>` | Level: off, low, medium, high, Boost, Super Boost |
| `35` from the glove | Side, level and stored powers |
| `38` from the glove | Side, battery and minutes left |

Off is `30 00`.

See `device-specs/devices/furygan-heat-system.yaml` for the full spec.
