# Hatch Rest (1st Generation)

> **Status**: Spec Available (unverified)
> **Protocol**: BLE (ASCII commands on a vendor service)
> **Manufacturer**: Hatch
> **Manufacturer Status**: Active — protocol closed, Hatch Sleep app in the stores

## Overview

The first Hatch Rest (sold as Hatch Baby Rest) is a Bluetooth night light and
sound machine. A client can switch it on and off, choose the sound, the
volume, the colour and a favourite, start an off timer and read the state.
Commands are short ASCII text with hex digits. No account or pairing is
needed.

This page does not cover the Rest+, which uses another service, or the Wi-Fi
models.

## Hardware

| Property | Value |
|----------|-------|
| Radio | Bluetooth LE |
| Power | Power adapter |
| Controls | Touch ring, sound, brightness and volume buttons |

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | `ble_direct` |
| Advertised | Company ID `0x0434`, then ASCII `R` or `r`, then the state record of `02260002` |
| Passphrase protection | not_applicable |
| Confidence | medium |

All Hatch products share the company ID, so check the byte after it. The
owner can rename the device, so the name is no help.

**Factory reset**: unknown.

## Pairing

| Property | Value |
|----------|-------|
| Pairing required | No |
| Security mode | `none` |
| Several connections | Reported to work |

Anyone in range can control it.

## Protocol Summary

### BLE Services

| UUID | Name | Properties |
|------|------|-----------|
| `02240002-5efd-47eb-9c1a-de53f7a2b232` | Command | write |
| `02240003-5efd-47eb-9c1a-de53f7a2b232` | Reply | read, notify |
| `02260002-5efd-47eb-9c1a-de53f7a2b232` | State | read, notify |
| `00002a19-0000-1000-8000-00805f9b34fb` | Battery level | read |

### Commands (ASCII)

| Text | Effect |
|------|--------|
| `SI01` / `SI00` | On / off |
| `SNxx` | Sound: 00 none, 02 stream, 03 noise, 04 dryer, 05 ocean, 06 wind, 07 rain, 09 bird, 0A crickets, 0B brahms, 0D twinkle, 0E rock-a-bye |
| `SVxx` | Volume, 00 to FF |
| `SCRRGGBBWW` | Colour, then brightness. `FEFEFE` is the rainbow |
| `SPxx` | Favourite 01 to 06 |
| `SDxxxx` | Off timer in seconds, 0000 cancels |
| `GI` `GC` `GN` `GV` `GD` `GT` | Read power, colour, sound, volume, timer, clock |

The reply is the data (for a read), then `OK`. Errors are `E01` to `E06`.

### State record

The record is a list of tags: `T` and four time bytes, `C` and red, green,
blue, brightness, `S` and sound, volume, `P` and the power bits. Example:
`54 00 00 00 00 43 11 22 33 44 53 05 66 50 00`.

The spec also describes the favourites, the ten schedules and the challenge
that opens the firmware update mode. Writing a favourite or schedule
replaces the stored one.

See `device-specs/devices/hatch-rest.yaml` for the full machine-readable spec.

## How sure are we?

- **Well supported**: power, sound, volume, colour, favourites and the state
  offsets. Three open clients and the vendor app agree.
- **From the vendor app only**: the tag names, the timer, the favourite and
  schedule records, and the update challenge.
- **Sources disagree about notifications**: the app expects one about every
  second. One integration found that its unit never sends any and reads every
  30 seconds.
- **Sources disagree about power**: with both top bits set the Rest is off,
  and with neither it is on. With only one set, the app says on and two Python
  clients say off.
- **Unknown**: the meaning of the button mask, and how to reset the unit.

## References

- [kjoconnor/pyhatchbabyrest](https://github.com/kjoconnor/pyhatchbabyrest)
- [j2deen/hatch_ha_rest_ble](https://github.com/j2deen/hatch_ha_rest_ble)
- [Marcus-L/m4rcus.HatchBaby.Rest](https://github.com/Marcus-L/m4rcus.HatchBaby.Rest)
- [Hatch Rest quick-start guide (PDF)](https://assets.ctfassets.net/r946yuk5s8du/6iRdAb9b2oNrxyCXQaLby8/932e09ea7285a4148ca2635bf031a45c/qsg_rest.pdf)
