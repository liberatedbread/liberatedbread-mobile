# Boogey Lights GEN1 LED Controllers

> **Status**: Spec Available (untested)
> **Protocol**: BLE
> **Manufacturer**: Boogey Inc. (Boogey Lights)
> **Manufacturer Status**: Active

## Overview

12 V LED strip controllers sold before June 2023. The model on the controller has no `G2` in
it. Newer ones are [GEN2](boogey-lights-gen2.md).

The spec offers on and off for the factory password, and describes how to build the rest.

!!! warning "Lights on a vehicle"
    Do not change the lights while riding or driving. Strobe effects can trigger seizures.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | `ble_direct` |
| Confidence | low (not tried here) |

1. Connect to a name containing `BOOGEYL`.
2. Turn on notifications on `0000ffe2` and send `:GET=PW?;` to learn the password.

## Pairing

No Bluetooth pairing. Every command carries a four-character password, `0000` from the factory.
The controller tells it to anyone who asks.

## Protocol Summary

Service `0000fff0`, write to `0000fff5`. Commands are text:

`PREFIX EFFECT SPEED RED GREEN BLUE BRIGHTNESS PASSWORD CHECKSUM ;`

The prefix is `:` for all zones, `#` for zone 1 and `%` for zone 2. Numbers are two capital hex
digits. The checksum is the negated sum of the characters, low byte only.

| Text | Meaning |
|---|---|
| `:0000FFFFFFFF000050;` | Full white |
| `:000000000000000000;` | Off |

## How sure are we?

- **One source:** all of it is from the vendor's app. Nobody is known to have tried it.
- **Disputed:** the checksum. The main part of the app leaves out the prefix character and the
  square colour picker includes it. The spec uses the main one.
- **Maybe:** the effect numbers, which are matched to the manual's list by their order.

See `device-specs/devices/boogey-lights-gen1.yaml` for the full spec.
