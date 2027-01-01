# Elvie Pump

> **Status**: Spec Available (untested)
> **Protocol**: BLE
> **Manufacturer**: Chiaro Technology (Elvie)
> **Manufacturer Status**: Active

## Overview

A wearable breast pump with Bluetooth. Its state, milk volume and session time can be read, and a session can be paused or ended.

Commands that start or strengthen the vacuum are marked with a caution in the spec.

!!! warning "This is a body-worn pump"
    Follow the manual of the pump. Too much vacuum or a long session can hurt. Keep the buttons on the pump within reach.

## Hardware

| Property | Value |
|---|---|
| Radio | Bluetooth LE |

## Initial Setup

| Property | Value |
|---|---|
| Setup required | No |
| Method | `ble_direct` |
| Passphrase protection | not_applicable |
| Confidence | low |

No account or login was seen on the Bluetooth side.

1. Close the vendor app on every phone nearby.
2. Scan for the device and connect.
3. Turn on notifications.
4. Read the pump state. Expect: A state byte from 0 to 5.

**Factory reset**: Turn the pump on, off the breast. Hold + and - together for 5 seconds. The lights flash and the pump turns off.

**New phone or network**: Nothing ties the device to one phone as far as we know.

## Pairing

The state list of the pump has "ready to bond", so it probably bonds with the phone.

## Protocol Summary

| Service | Characteristic | Access | Role |
|---|---|---|---|
| Battery `0000180f-0000-1000-8000-00805f9b34fb` | `00002a19-0000-1000-8000-00805f9b34fb` | read, notify | Battery level |
| Device information `0000180a-0000-1000-8000-00805f9b34fb` | `00002a29-0000-1000-8000-00805f9b34fb` | read | Maker |
| Device information `0000180a-0000-1000-8000-00805f9b34fb` | `00002a27-0000-1000-8000-00805f9b34fb` | read | Hardware revision |
| Device information `0000180a-0000-1000-8000-00805f9b34fb` | `00002a26-0000-1000-8000-00805f9b34fb` | read | Firmware revision |
| Device information `0000180a-0000-1000-8000-00805f9b34fb` | `00002a23-0000-1000-8000-00805f9b34fb` | read | System ID |

| Pump characteristic | Use |
|---|---|
| `189abb64-2b50-11e7-85c2-fcaa142b0bea` | Command |
| `1f26b1a4-2b50-11e7-99a8-fcaa142b0bea` | Pump state |
| `32daa188-2b50-11e7-bff1-fcaa142b0bea` | Bottle |
| `2e418704-2b50-11e7-b209-fcaa142b0bea` | Session time |
| `e896548c-4b2c-4f8c-b5ab-ba209525e897` | Level sensor raw values |
| `be34b890-fcf7-11e6-bb3b-fcaa142b0bea` | Clock |
| `ea0b2b14-aafc-2890-e611-a6f3de55935b` | Stored sessions |
| `ea0b2b14-aafc-b7b0-e611-a6f3be814c9b` | Session data |
| `f01d5b50-2b64-11e7-b85b-fcaa142b0bea` | Firmware loader |
| `deb80002-3722-4b00-a2bb-34bf65be0de7` | Elvie Stride: control answers |
| `deb80001-3722-4b00-a2bb-34bf65be0de7` | Elvie Stride: control |
| `77c50001-1c2c-409b-ad02-5ecb357d1804` | Elvie Stride: data write |
| `77c50002-1c2c-409b-ad02-5ecb357d1804` | Elvie Stride: data |

| Command | Bytes |
|---|---|
| Start pumping. | `10 10` |
| End the session. | `07` |
| Pause. | `08` |
| Go on after a pause. | `09` |
| Change between stimulation and expression. | `0a` |
| Change the vacuum level. | `0b {level}` |
| Tell the pump which breast it is on. | `0e {side}` |

See `device-specs/devices/elvie-pump.yaml` for every field.

## How sure are we?

Well supported:

- The characteristics and the one-byte commands. They are plain in the app.

Maybes:

- The unit of the milk volume (probably ml).
- The scan name. The app looks for names that contain `PUMP`, which is a common word.

Still unknown:

- The service UUIDs. The app finds the characteristics without them.
- The unit of the milk volume.
- The protobuf messages of the Elvie Stride.
- Elvie Trainer. It uses another app.

## References

No public page about this protocol was found in the research.
