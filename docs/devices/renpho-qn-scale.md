# Renpho and QN-Scale Body Scales

> **Status**: Spec Available (unverified)
> **Protocol**: BLE (several protocols behind the same names)
> **Manufacturer**: Renpho and rebadges (QN / Chipsea hardware)
> **Manufacturer Status**: Active — protocol closed, RENPHO Health app in the stores

## Overview

These bathroom scales measure weight and body impedance. The product name
does not tell you which protocol a scale speaks. The code on the sticker
under it (HVIN or FCC ID) does.

!!! warning "Not with a pacemaker or during pregnancy"
    The impedance measurement passes a small current through the body. The
    manual says not to use it with an implanted device or during pregnancy.
    Body-fat numbers are estimates.

## Hardware

| Sticker code | Sold as | Protocol |
|--------------|---------|----------|
| `ESCS20MA2`, `ESCS20MN`, `ESCS20M` | ES-CS20M, ES-26M, ES-32MD | QN, service `fff0` |
| `ES30MA2` | ES-28ML, ES-30M | QN, service `fff0` |
| `RMSB01` | R-MSB01 | QN, scrambled resistance |
| `2ANDX-CS20M` | Arboleaf CS20M | QN, service `ffe0` |
| `ESCS20MB1`, `ES26BBB`, `RA012N`, `RA016` | ES-CS20M, ES-26BB-B, R-A012, R-A016 | 55 AA, basic |
| `ESCS20MB2` | ES-CS20M, Elis 1 | 55 AA, extended |
| `2APXUES-CS20M` | ES-CS20M | Broadcast only |

The table comes from an open integration. It lists the `ffe0`, 55 AA and
broadcast rows as experimental.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | `ble_direct`: step on, then connect at once |
| Advertised | `QN-Scale…` or `Renpho-Scale…`; 55 AA scales use company ID `0x1A10` |
| Passphrase protection | not_applicable |
| Confidence | medium |

**Factory reset**: unknown. The manual mentions a five-second reset button on
rechargeable models, but not what it erases.

## Pairing

None. Some newer scales send a challenge on service `ae00` first. The answer
uses fixed numbers that are the same in every scale, and they are in the spec.

## Protocol Summary

### QN frames

```
type | length | vendor byte | data | checksum
```

The checksum is the sum of the bytes before it. Copy the vendor byte from the
scale's first frame. The scale leads, and you answer:

| Scale sends | You send |
|-------------|----------|
| `12` | `13`, the display unit |
| `14` | `20`, the time |
| `21` | A guest profile, if the frame is 5 or 6 bytes long |
| `10` | Nothing until the final status, then `1f` |

Weight is in bytes 3–4 of an 11-byte `10` frame, or 5–6 of a 14- or 15-byte
one. It is high byte first, in 0.01 kg.

### 55 AA frames

```
55 aa | type | length u16 BE | data | checksum
```

Type `14` is the basic measurement: status, weight (u32, 0.01 kg) and
resistance. Extended scales send type `18`, and only after they get a profile.

### Broadcast

Manufacturer data starting `aa bb` under company `0xFFFF`. Weight is in bytes
17–18, low byte first, in 0.01 kg.

!!! warning "Some requests delete data"
    Sending a stored reading also removes it from the scale. `a0 0d 04`
    deletes users, and 55 AA type `95` clears every stored reading. Use the
    guest profile, and never write to a numbered user slot.

`tests/test_renpho_qn_scale_spec.py` checks the frames and the challenge
example.

See `device-specs/devices/renpho-qn-scale.yaml` for the full machine-readable
spec.

## How sure are we?

- **Well supported**: the live weight frames. Three open clients decode
  recordings from real scales. This project has not tested one.
- **Sources disagree about the clock**: three different zero times are in use,
  up to 13 hours apart.
- **Sources disagree about the broadcast stable flag**: one client uses bit 5
  and the other bit 0.
- **Sources disagree about stored resistance**: the position and byte order
  differ between clients.
- **Unknown**: which newer scales use which QN dialect.

## References

- [renpho-escs20m](https://github.com/ronnnnnnnnnnnnn/renpho-escs20m)
- [renpho_fitness_scale_ble](https://github.com/ronnnnnnnnnnnnn/renpho_fitness_scale_ble)
- [ble-scale-sync](https://github.com/KristianP26/ble-scale-sync)
- [Gadgetbridge: Chipsea scales](https://gadgetbridge.org/gadgets/scales/chipsea/)
- [Renpho ES-CS20M manual](https://www.manualslib.com/manual/2570568/Renpho-Es-Cs20m.html)
