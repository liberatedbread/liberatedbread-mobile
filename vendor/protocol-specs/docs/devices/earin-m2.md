# Earin M-2 Earbuds

> **Status**: Spec Available (untested)
> **Protocol**: BLE
> **Manufacturer**: Earin
> **Manufacturer Status**: Shutdown

## Overview

True-wireless earbuds from 2017, from a company that no longer exists. They still play
music. The battery level, the name and the bass boost needed the app, which talks to them
in short lines of text.

The M-1 used a different app, and nobody has shown that it answers the same commands.

The facts come from reading the Android app. This project has not tried them on a device.

Machine-readable spec: `device-specs/devices/earin-m2.yaml`. Where this page and the spec
disagree, the spec wins.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | `ble_direct` |
| Advertised name | Not recorded. Look for the service `be7386e3-…` |
| Passphrase protection | not_applicable (no network) |
| Confidence | low (app review only) |

## Pairing

| Property | Value |
|----------|-------|
| Pairing required | Yes |
| Bonding | `required` |

## Talking to them

1. Subscribe to `19df2d7b-c4d0-47ff-a8f4-61173f363a42` and to
   `619a19cb-64d4-4728-81f4-3684aa7bcc66`.
2. Write a command to `19df2d7b-…`, as text with a carriage return at the end:
   `GET VERSION` and then the byte `0d`.
3. The answer arrives on the same characteristic: the command, `OK` or `FAIL`, then any
   data in square brackets. `619a19cb-…` carries only events.

| Command | Gives |
|---|---|
| `GET VERSION`, `GET SERIAL`, `GET NAME` | Identity |
| `DO VBAT EVENT` | Battery events: which bud, millivolts, percent |
| `GET AUDIO ENHANCEMENT` | Bass boost |
| `GET SOUND MODE` | Sound mode |

A command with data puts it in brackets after a length byte: `SET NAME` with `AB` is
`SET NAME [`, `02`, `AB]`, `0d`. Inside the data, `0d` becomes `7d 2d` and `7d` becomes
`7d 9d`.

The app also has factory and repair commands. The spec lists the ones to stay away from.

## References

- Research note: `research-notes/earin-m1.md`, with the app version and its hash
