# Gerbing / Gyde Thermogauge

> **Status**: Spec Available (tested on one 7 V controller, no garment attached)
> **Protocol**: BLE GATT
> **Manufacturer**: Gerbing / Gyde
> **Manufacturer Status**: Line discontinued, app withdrawn from Google Play

!!! warning "This controls heat against the skin"

    Start low, keep Off one tap away, and do not use it on anyone who cannot
    feel or react to heat. **Losing the Bluetooth link does not turn the heat
    off:** a tested controller still held its level after 65 seconds. Turn it
    off before you disconnect. Try a new client on a garment nobody is wearing.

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
| Confidence | High; tried on a 7V rev1 controller, firmware 4 |

Match by name only. The tested controller calls itself `Gerbing 7V rev1` and
advertises just the standard Battery Service. The Snooz sound machine does
advertise the heat service, with different commands.

**Factory reset**: none known.

## Pairing

None needed. The tested controller took reads and heat writes without it.

## Protocol Summary

| UUID | Role |
|------|------|
| `0313fb4e-198b-4f64-a883-52b218c10ccc` | Device type (read) |
| `90759319-1668-44da-9ef3-492d593bd1e5` | Heat output 1 (read, write) |
| `80c37f00-cc16-11e4-8830-0800200c9a66` | Heat output 2 (read, write) |
| `ab06bd91-cc16-11e4-8830-0800200c9a66` | Temperature input 1 (read) |
| `ab06bd92-cc16-11e4-8830-0800200c9a66` | Temperature input 2 (read) |
| `00002a19-0000-1000-8000-00805f9b34fb` | Battery percent (read, notify) |
| `1d14d6ee-fd63-4fa1-bfa4-8f47b42119f0` | Silicon Labs update service; the app never uses it |

A heat write is one raw byte, 0 to 100, with no header. The app does not clamp
it, so a client must. Read it back to confirm; heat does not notify. The two
outputs keep separate values.

The app takes the device type's high digit as the number of heat outputs and
the low digit as the number of temperature inputs. The tested controller
answers `01`, yet both heat outputs accept levels, so don't hide controls
because of it.

Temperature is one byte, 0 when no sensor is connected, and shown as `ceil((raw / 2 + 85) / 5) * 5`, probably in
°F. When the measured byte is from 60 to 141 the app shows the heat byte
through the same formula, as a setpoint from 85 to 135. The byte it writes is
unchanged.

On 7 V models the *app*, not the controller, cuts both outputs to 20 when the
battery reaches 20% or less. A replacement client has to do that itself.

## What is not known

- Whether the output stays powered after the link drops, and whether it ever times out.
- What a value above 100 does, and whether temperatures are really in °F.
- How the 12 V models differ.
- Whether any firmware image exists.

## References

- [Machine-readable spec](https://github.com/liberatedbread/liberatedbread-protocol-specs/blob/main/device-specs/devices/gerbing-thermogauge.yaml)
- [Archived vendor instructions (PDF)](https://web.archive.org/web/20190915164123/https://www.gerbing.com/Content/Images/uploaded/Gyde_How_it_works_PG3_bluetooth.pdf)
