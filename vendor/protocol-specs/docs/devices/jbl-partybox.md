# JBL PartyBox speakers

> **Status**: Spec Available (untested)
> **Protocol**: BLE
> **Manufacturer**: Harman (JBL)
> **Manufacturer Status**: Active

## Overview

Big party speakers. Music comes over normal Bluetooth. Volume, playback, battery and lights go over
a Bluetooth LE service that needs no login.

!!! warning "Very loud"
    The volume goes from 0 to 32. Go up in small steps.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | `ble_direct` |
| Confidence | low |

**Factory reset** (not tried here):

1. Turn the speaker on.
2. Hold the play button and the light button together for more than 10 seconds. The manual shows them only as symbols, so check the picture in it.

Goes back to factory settings. Paired phones are forgotten.

## Pairing

Pairing required: No. Security mode: `unknown`. The app opens the control service without a bond. For music the speaker keeps 8 phones, and an old phone may ask for the code 0000.

## Protocol Summary

| UUID | Name | Properties |
|------|------|-----------|
| `65786365-6c70-6f69-6e74-2e636f6d0000` | Control | service |
| `65786365-6c70-6f69-6e74-2e636f6d0002` | To the speaker | write, write without response |
| `65786365-6c70-6f69-6e74-2e636f6d0001` | From the speaker | notify |

### Frame

`aa`, command, length, data. The answers are lists: speaker number, then tag, length, value for
each thing the speaker reports. `aa 41 00` asks for playback, and `aa 43 04 00 41 01 02` is play.

JBL headphones use the same service and frame with other command numbers, see
[JBL headphones](jbl-headphones.md).

See `device-specs/devices/jbl-partybox.yaml` for the full machine-readable spec.

## How sure are we?

- **Well supported**: the service, the aa frame, the playback commands
- **Well supported**: the product numbers, which are in the app's own list
- **Maybe**: the PartyBox Ultimate does not take these commands. The app sends it other frames with JSON text, and gets answers on the characteristic it writes to
- **Maybe**: the advertisement layout was not readable
- **Unknown**: The layout of the light commands.
- **Unknown**: The Wi-Fi interface of the PartyBox Ultimate.
- **Not tested**: none of this was run on a device by this project.

## References

- [PartyBox 310 owner's manual](https://be.jbl.com/on/demandware.static/-/Sites-masterCatalog_Harman/default/dw3203d8e4/pdfs/JBL_PARTYBOX%20710_OM_SOP_EN_V6.pdf)
- [PartyBox Stage 320 owner's manual](https://be.jbl.com/on/demandware.static/-/Sites-masterCatalog_Harman/default/dw26a047bf/pdfs/JBL_PARTYBOX_STAGE_320_OM_Global_EN_V4.pdf)
