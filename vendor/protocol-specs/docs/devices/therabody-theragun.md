# Therabody Theragun and Recovery Devices

> **Status**: Spec Available (untested)
> **Protocol**: BLE (framed commands)
> **Manufacturer**: Therabody
> **Manufacturer Status**: Active

## Overview

Theragun massage guns, with notes on TheraFace, SmartGoggles, the heat wraps, RecoveryAir and JetBoots. The entities are for the massage guns: battery, speed, state, stop and pause.

!!! warning "These commands start motors, heat and air pressure on a person's body"
    Nothing here was tried on a device. Keep a hand on the device's own button, start at the lowest speed, and never start one from another room. Follow the manual's list of people who should not use it. Do not send the heat, cold, current or pressure commands to a person before they are checked on a bare device.

## Hardware

| Property | Value |
|----------|-------|
| Radio | Bluetooth LE |
| Advertised names | `Theragun…`. Older guns may use only `PRO`, `PRIME`, `ELIT` or `LIV2` |
| Characteristics | `ffe2` write, `ffe1` notify |

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | `ble_direct` |
| Passphrase protection | not_applicable |
| Confidence | low |

1. Turn on the massage gun.
2. Connect, subscribe to ffe1 and send get_version. Expect: A reply that starts BB.
3. Send get_status, or status_updates_on. Expect: status replies with 10 at byte 2.

**Factory reset**: No reset steps were found for the massage guns.

## Pairing

The app sends no key. RecoveryAir takes a fixed pairing code.

## Protocol Summary

```
aa | checksum | command | length | data
```

The checksum is the sum of every byte after it. Replies start `bb`. Numbers are high byte first.

| Command | Purpose |
|---|---|
| `10` | Status |
| `20` | Version |
| `55` | Status updates on or off |
| `01` | Speed (advanced) |
| `02` | Control: motor, light, heat, cold, stop, pause |

RecoveryAir and JetBoots use another frame, which starts `55 aa`. Its tables and those of the other products are under `protocol_details`.

See `device-specs/devices/therabody-theragun.yaml` for every field.

## How sure are we?

Medium. Everything was read from one vendor app. Nobody saw the names on air. The speed is probably strokes per minute. The unit of the force is not known.

Still unknown:

- Advertised names and advertisement data on air.
- Units of force and of the goggles' temperature.
- The RecoveryAir service UUID.
- Which features each massage gun has.

## References

- [Theragun PRO manual](https://archive.org/download/manual-theragun-pro/Manual-Theragun-Pro.pdf)
- [Theragun Pro Gen 5 manual](https://cdn.shopify.com/s/files/1/0671/4097/6867/files/Theragun-Pro-Gen-5-User-Manual.pdf?v=1739407780)
- [Theragun Elite manual](https://cdn.shopify.com/s/files/1/0671/4097/6867/files/Theragun-Elite-User-Manual.pdf?v=1739407780)
- [Theragun Prime Plus manual](https://cdn.shopify.com/s/files/1/0644/5944/0201/files/Theragun-Prime-Plus-User-Manual.pdf?v=1739407789)
- [FCC filing 2AU6TPRO-02](https://fccid.co/fcc/2AU6TPRO-02)
