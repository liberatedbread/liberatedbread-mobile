# Gerbing / Gyde Thermogauge

> **Status**: Spec Available (static analysis; untested on hardware)
> **Protocol**: BLE GATT
> **Manufacturer**: Gerbing / Gyde
> **Manufacturer Status**: Line discontinued, app withdrawn from Google Play

!!! warning "This controls heat against the skin"

    Start low, keep Off one tap away, and do not use it on anyone who cannot
    feel or react to heat. What the controller does when the Bluetooth link
    drops is not known. Try a new client on a garment nobody is wearing.

## Overview

An inline controller that plugs between a heated garment and its 7 V or 12 V
supply. The app never needed an account or the internet, so a local client can
replace it completely.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | `ble_direct` |
| Advertised name | Contains `Gerbing` or `Gyde`; `12V` marks the 12 V model |
| Passphrase protection | `not_applicable` |
| Confidence | High for the app's behaviour; no hardware test |

Match by name only. The Snooz sound machine advertises the same heat-service
UUID, with different commands.

**Factory reset**: none known.

## Pairing

The app makes no bonding call and exchanges no credential. Whether the
controller accepts a bond is not known.

## Protocol Summary

| UUID | Role |
|------|------|
| `0313fb4e-198b-4f64-a883-52b218c10ccc` | Device type: high nibble heat outputs, low nibble temperature inputs |
| `90759319-1668-44da-9ef3-492d593bd1e5` | Heat output 1 |
| `80c37f00-cc16-11e4-8830-0800200c9a66` | Heat output 2 |
| `ab06bd91-cc16-11e4-8830-0800200c9a66` | Temperature input 1 |
| `ab06bd92-cc16-11e4-8830-0800200c9a66` | Temperature input 2 |
| `00002a19-0000-1000-8000-00805f9b34fb` | Battery percent |

A heat write is one raw byte, 0 to 100, with no header. The app does not clamp
it, so a client must.

Temperature is one byte, shown as `ceil((raw / 2 + 85) / 5) * 5`, probably in
°F. When the measured byte is from 60 to 141 the app shows the heat byte
through the same formula, as a setpoint from 85 to 135. The byte it writes is
unchanged.

On 7 V models the *app*, not the controller, cuts both outputs to 20 when the
battery reaches 20% or less. A replacement client has to do that itself.

## What is not known

- Link-loss behaviour, and what a value above 100 does.
- The real characteristic properties, and whether anything notifies.
- No firmware image or update path was found.

## References

- [Machine-readable spec](https://github.com/liberatedbread/liberatedbread-protocol-specs/blob/main/device-specs/devices/gerbing-thermogauge.yaml)
- [Archived vendor instructions (PDF)](https://web.archive.org/web/20190915164123/https://www.gerbing.com/Content/Images/uploaded/Gyde_How_it_works_PG3_bluetooth.pdf)
