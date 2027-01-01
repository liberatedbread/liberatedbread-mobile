# Viatom / Wellue O2Ring Oximeters

> **Status**: Spec Available (untested)
> **Protocol**: BLE (framed requests)
> **Manufacturer**: Viatom (Shenzhen Viatom Technology)
> **Manufacturer Status**: Active

## Overview

Overnight oximeters sold as O2Ring, Checkme O2, SleepU, Oxylink, WearO2 and more. A client polls for SpO2, pulse, movement and battery, and can read the stored nights.

There are two protocols. Older rings use frames that start `aa`. The O2Ring S and its relatives use frames that start `a5` on other UUIDs, and may encrypt.

!!! warning "Readings from this spec are not for medical decisions or for alarms"
    The layouts come from reading an app and were never checked against the ring's own display. Do not use them to decide on oxygen, medicine or urgent care, and do not replace the ring's own alarm with a client. Movement, cold hands and poor contact give wrong values.

## Hardware

| Property | Value |
|----------|-------|
| Radio | Bluetooth LE |
| Advertised names | `O2Ring`, `SleepU`, `Oxylink`, `WearO2`, `KidsO2` and more |
| Older service | `14839ac4-7d7e-415c-9a42-167340cf2339` |
| Newer service | `e8fb0001-a14b-98f9-831b-4e2941d01248` |

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | `ble_direct` |
| Passphrase protection | not_applicable |
| Confidence | low |

1. Put the ring on. It turns on by itself.
2. Connect, ask for an MTU of 247 and subscribe to the reply characteristic.
3. Send get_info, then set_clock, then get_live about once a second. Expect: one reply for each request. Wait for it before the next request; the app allows six seconds.

**Factory reset**: A factory reset command exists. It was not tried, and no button steps were found.

## Pairing

None was seen on the older protocol. An advertisement byte asks for pairing on some models.

Some units of both protocols want an encrypted session. Two advertisement bytes say so. The steps are in the spec.

## Protocol Summary

### Older frame

```
aa | command | ff xor command | counter u16 | length u16 | data | crc8
```

The CRC-8 uses polynomial 07 and start 00. Replies start `55` and do not repeat the command, so send one request at a time.

### Live reply (command `17`)

| Byte | Field | Unit |
|---|---|---|
| 7 | SpO2 | % |
| 8-9 | Pulse | bpm |
| 10-13 | Steps |  |
| 14 | Battery | % |
| 15 | Charge state |  |
| 16 | Movement | raw |
| 17 | Perfusion index | raw |
| 18 | Worn |  |
| 19 | Alarms, on some firmware |  |

The newer live reply, both stored-night files and the waveform are in the spec.

See `device-specs/devices/viatom-o2ring.yaml` for every field.

## How sure are we?

Medium. Everything was read from one vendor app, which builds and checks these frames itself. Nobody checked a value against a ring. The units of SpO2 and pulse are clear. The perfusion index has no stated unit, so it stays raw. The values that mean no contact are a guess.

Still unknown:

- Units of the times in an older stored night.

## References

- [Wellue O2Ring S8-AW manual](https://fccid.co/api/files/s1/2adxk_s8_aw_usersmanual_7403217_b162ebcf79.pdf)
- [Wellue O2Ring S9 manual](https://fccid.co/api/files/s1/2adxk_s9_usersmanual_7403686_e54ebbf26f.pdf)
