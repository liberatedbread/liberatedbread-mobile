# eufy Blood Pressure Monitor T9201

> **Status**: Spec Available (untested)
> **Protocol**: BLE
> **Manufacturer**: eufy (Anker Innovations)
> **Manufacturer Status**: Active

## Overview

A Bluetooth cuff. It sends the cuff pressure while it measures, then the result.

!!! warning "Do not decide on treatment from a reading made with this spec. Do not start the cuff from afar"
    The layout was read from an app and never compared with the monitor's own display. Trust the display. The start command inflates the cuff on a person's arm.

## Hardware

| Property | Value |
|----------|-------|
| Radio | Bluetooth LE |
| Advertised name | `eufy T9201` |
| Service | `fff0`, a generic number |

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | `ble_direct` |
| Passphrase protection | not_applicable |
| Confidence | low |

1. Put on the cuff and turn on the monitor.
2. Connect at once and subscribe to the notify characteristic. Expect: notifications while it measures.

**Factory reset**: No reset steps were found.

## Pairing

None was seen in the app.

## Protocol Summary

Commands go to `fff3`. `ff fd 02 01` starts a measurement and `ff fd 02 02` stops it. Messages come from `fff4`. Test them in this order:

| Test | Meaning |
|---|---|
| Starts `ff fe` | Error, power off or a request for the time |
| Byte 0 has bit `20` | Still measuring. Byte 1 is the cuff pressure |
| Anything else | Result: systolic at 2, diastolic at 4, pulse at 8, user at 9 |

The spec gives no fixed reading format for a generic client, because a wrong match would show a false blood pressure.

See `device-specs/devices/eufy-t9201-blood-pressure.yaml` for every field.

## How sure are we?

Medium for the commands. The app takes the pressures as mmHg and ignores the kPa flag. If that flag is set, show no reading.

Still unknown:

- Number format with the kPa flag set.
- Bytes 1, 3 and 5 to 7 of a result.
- Whether stored readings can be read.

## References

No public page about this protocol was found. The facts come from the vendor's app.
