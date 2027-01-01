# LaserPecker engravers

> **Status**: Spec Available (untested)
> **Protocol**: BLE
> **Manufacturer**: LaserPecker (Shenzhen Hingin Technology)
> **Manufacturer Status**: Active

## Overview

Desktop laser engravers. This page lets a client find one, tell the model and read what it is
doing. It gives no command that fires the laser or moves the head.

!!! danger "Laser"
    Do not try unknown bytes on an engraver. It may start to burn.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | `ble_direct` |
| Confidence | low |

**Factory reset**: No reset steps were found.

## Pairing

Pairing required: Unknown. Security mode: `unknown`. The app was not seen to ask for a bond.

## Protocol Summary

| UUID | Name | Properties |
|------|------|-----------|
| `0000abf0-0000-1000-8000-00805f9b34fb` | LP5 link | service |
| `0000abf1-0000-1000-8000-00805f9b34fb` | To the engraver | write without response |
| `0000abf2-0000-1000-8000-00805f9b34fb` | From the engraver | notify |
| `0000abf3-0000-1000-8000-00805f9b34fb` | Wi-Fi setup, to the engraver | write |
| `0000abf4-0000-1000-8000-00805f9b34fb` | Wi-Fi setup, from the engraver | notify |
| `0000fff0-0000-1000-8000-00805f9b34fb` | LP1, LP3 and LP4 link (write `fff2`, notify `fff1`) | service |
| `49535343-fe7d-4ae5-8fa9-9fafd205e455` | LP2 link (write `49535343-8841…`, notify `49535343-1e4d…`) | service |

### Frame

`aa bb`, length, data, sum. The length counts the data and the two sum bytes. The sum adds the
data bytes, high byte first.

To put an LP5 on Wi-Fi, write the text `A1="name","password"` to `abf3`. The app then sends the same
frames over TCP port 1111.

See `device-specs/devices/laserpecker-engravers.yaml` for the full machine-readable spec.

## How sure are we?

- **Well supported**: the names, the frame and its checksum
- **Well supported**: the three read-only questions
- **Well supported**: the services of the LP1 to LP5, from a settings file in the app
- **Maybe**: the order of the status bytes was read from code, and short answers from older models may stop early
- **Maybe**: the mode numbers for engraving, preview and idle
- **Unknown**: Error numbers.
- **Unknown**: Settings answer.
- **Unknown**: The service of the LX models and the LP2 Plus.
- **Not tested**: none of this was run on a device by this project.

## References

- [LP5 user manual](https://cdn.shopify.com/s/files/1/0782/4015/3922/files/LP5-user-manual-EN-online.pdf)
