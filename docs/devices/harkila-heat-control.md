# Härkila HEAT Control Clothing

> **Status**: Spec Available (untested)
> **Protocol**: BLE
> **Manufacturer**: Härkila
> **Manufacturer Status**: Active

## Overview

Heated hunting clothing that runs from a USB power bank and holds the temperature it is set to.
Härkila products that use iWarm or clim8 have different protocols.

**This heats clothing worn against the body and can burn skin.** Start low, keep Off within one tap,
and do not use it on anyone who cannot feel or react to heat.

What the heater does when the connection is lost is not known, so send Off before disconnecting.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | `ble_direct` |
| Advertised name | `Button` |
| Confidence | medium (from the vendor's app, not tried) |

Connect the pocket lead to a charged power bank. The first time, press and hold the control
button on the garment until it flashes blue quickly.

## Pairing

The client makes up an eight-byte key, sends it once in pairing mode, and sends it again on
every later connection. Keep it private. There is no Bluetooth pairing.

## Protocol Summary

Service `226c0000-6476-4566-7562-66734470666d`. Write to `226c00aa…`, listen on `226c00bb…`.
A frame is `43 47`, the command, `01`, the number of data bytes, and the data. Replies have
`00` in place of `01`, and the last byte is the result.

| Send | Meaning |
|---|---|
| `43 47 01 01 08` + key | Pair |
| `43 47 02 01 08` + key | Verify, first on each connection |
| `43 47 03 01 00` | Read the temperature |
| `43 47 04 01 01 26` | Set 38 °C. The app offers 30 to 53 |
| `43 47 05 01 01 01` | Heat on |
| `43 47 05 01 01 00` | Heat off |

The garment also sends text such as `Temp=38 Status=0`. Status 0 is on.

`Button` is a name many products could use, so check for the service before sending anything.

See `device-specs/devices/harkila-heat-control.yaml` for the full spec.

## References

- [Härkila HEAT](https://harkila.com/en-us/explore/heat)
