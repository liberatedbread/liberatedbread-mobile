# BRAVEN Ready Speakers

> **Status**: Identify-only (untested)
> **Protocol**: Bluetooth Classic (RFCOMM, GAIA)
> **Manufacturer**: Braven (ZAGG)
> **Manufacturer Status**: Unsupported

## Overview

Outdoor Bluetooth speakers. The brand is gone, but music still works with any phone. The app
could also rename the speaker, change the sound and update it. Those commands have not been
worked out.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes: ordinary pairing |
| Method | `bt_classic_pairing` |
| Confidence | medium (not tried here) |

1. Hold the power button for 2 to 3 seconds. The speaker starts pairing by itself.
2. Choose `BRAVEN READY ELITE` or `BRAVEN READY SOLO`.
3. Open the service `00001107-d102-11e1-9b23-00025b00a5a5`.

## Pairing

For a second device, hold the Bluetooth button for 2 to 3 seconds. The speaker remembers eight.
To reset a Ready Elite, hold the button under the back cover for 8 to 10 seconds.

## Protocol Summary

Qualcomm's GAIA format: `ff 01`, flags, length of the data, `00 0a`, command, data. Numbers have
the high byte first.

| Frame | Meaning |
|---|---|
| `ff 01 00 00 00 0a 03 00` | Protocol version |
| `ff 01 00 00 00 0a 03 02` | Battery, in millivolts |

An answer has the same command with `0x8000` added, then a status. 0 is success.

## How sure are we?

- **Good:** that the app uses GAIA. Its service UUID is in the app.
- **Not tried on a Braven speaker:** the two reads. They come from Qualcomm's sample code.
- **Maybe:** firmware updates over Bluetooth, and the Ready Active and Prime working the same way.

See `device-specs/devices/braven-ready-speakers.yaml` for the full spec.
