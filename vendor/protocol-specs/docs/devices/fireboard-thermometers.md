# FireBoard thermometers

> **Status**: Spec Available (untested)
> **Protocol**: BLE
> **Manufacturer**: FireBoard Labs
> **Manufacturer Status**: Active

## Overview

FireBoard thermometers send their probe temperatures over Bluetooth as JSON text. Write one byte to start, then listen.

## Hardware

| Property | Value |
|---|---|
| Radio | Bluetooth LE and Wi-Fi |
| Advertised service | `d6131640-d7de-11e4-b9d6-1681e6b88ec1` |

## Initial Setup

| Property | Value |
|---|---|
| Setup required | No |
| Method | `ble_direct` |
| Passphrase protection | not_applicable |
| Confidence | medium |

Wi-Fi and the account are set up in the vendor app. Bluetooth readings do not need them, as far as the open client shows.

1. Close the vendor app on every phone nearby.
2. Scan for the device and connect.
3. Turn on notifications.
4. Write 01 to the control characteristic. Expect: One notification for each probe, again and again.

**Factory reset**: No reset steps were found.

**New phone or network**: Nothing ties the device to one phone as far as we know.

## Pairing

No pairing step was seen in the code we read. It may still happen on a real device.

## Protocol Summary

| Service | Characteristic | Access | Role |
|---|---|---|---|
| Temperatures `d6131640-d7de-11e4-b9d6-1681e6b88ec1` | `c2f780ec-45e1-452b-a879-327e3140d1e8` | write | Control |
| Temperatures `d6131640-d7de-11e4-b9d6-1681e6b88ec1` | `c2f780ec-45e1-452b-a879-327e3140d1f1` | notify | Readings |
| Temperatures `d6131640-d7de-11e4-b9d6-1681e6b88ec1` | `c2f780ec-45e1-452b-a879-327e3140d1f2` | notify | Sensor log |
| Temperatures `d6131640-d7de-11e4-b9d6-1681e6b88ec1` | `c2f780ec-45e1-452b-a879-327e3140d1f0` | notify | Device log |
| Temperatures `d6131640-d7de-11e4-b9d6-1681e6b88ec1` | `c2f780ec-45e1-452b-a879-327e3140d1f7` | notify | Wi-Fi status |
| Temperatures `d6131640-d7de-11e4-b9d6-1681e6b88ec1` | `c2f780ec-45e1-452b-a879-327e3140d1e9` | read, notify | Device identity |
| Temperatures `d6131640-d7de-11e4-b9d6-1681e6b88ec1` | `c14f46c2-90d3-4c7c-9619-aa02aa3ddafa` | notify | Fan drive log |
| Temperatures `d6131640-d7de-11e4-b9d6-1681e6b88ec1` | `1b34d364-2156-4483-9389-e0eb6ccf8681` | notify | Alerts |
| Temperatures `d6131640-d7de-11e4-b9d6-1681e6b88ec1` | `e2680195-eb8d-4f2b-970a-cffc0b937ea6` | notify | Missed readings |
| Temperatures `d6131640-d7de-11e4-b9d6-1681e6b88ec1` | `c3f780ec-45e1-452b-a879-327e3140d1f2` | notify | Wireless probes in range |

### Commands

| Name | Bytes (hex) or text | What it does | Evidence |
|---|---|---|---|
| `start` | `01` | Start the temperature messages. | reported |

Example message: `{"channel":1,"temp":225.0,"degreetype":2}`. Here 2 means Fahrenheit and 1 means Celsius.

The vendor app sends JSON requests to the control characteristic, for example
`{"request_type":"setdegreetype","degreetype":"2"}`. A long message goes as the text `bom`, the parts,
then the text `eom`. The spec lists the requests, with the fan control.

See `device-specs/devices/fireboard-thermometers.yaml` for every field.

## How sure are we?

Well supported:

- The message fields. The app and an open client agree.
- The JSON requests and the role of each characteristic, from the app.

Maybes:

- That a temperature of 0 always means an empty socket.
- That one byte 01 is enough to start. Only the open client does this.

Still unknown:

- Which models have the fan drive.
- The exact text form of the date.

## References

- [cwmauze/fireboard-ble](https://github.com/cwmauze/fireboard-ble)
