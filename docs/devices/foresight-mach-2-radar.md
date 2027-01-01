# Foresight Mach 2 speed radar

> **Status**: Spec Available (untested)
> **Protocol**: BLE
> **Manufacturer**: Foresight Sports
> **Manufacturer Status**: Active

## Overview

A speed radar for sport. Each measured speed arrives as plain text over Bluetooth. You can switch between cars and balls, and between mph and km/h.

## Hardware

| Property | Value |
|---|---|
| Radio | Bluetooth LE |
| Advertised service | `00001948-1000-8000-0080-5f9b34fb3100` |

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
4. Read text from the speed characteristic. Expect: Numbers with spaces between them.

**Factory reset**: No reset steps were found.

**New phone or network**: Nothing ties the device to one phone as far as we know.

## Pairing

No pairing step was seen in the code we read. It may still happen on a real device.

## Protocol Summary

| Service | Characteristic | Access | Role |
|---|---|---|---|
| Car or ball `9f3f46a7-fcc2-4562-83a3-716e06a38bc9` | `9f3f46a7-fcc2-4562-83a3-716e06a38bc9` | read, write, indicate | Car or ball |
| Live speed `9f3f46a7-fcc2-4562-83a3-716e06a38bc5` | `0dd92622-b3cc-458b-9093-0e842dd41bcd` | notify | Live speed |
| Display `39a9c7b9-961e-4600-b35c-5854713359df` | `5d4abc40-fd8a-43f6-a382-e656c2df6283` | read, write | Display |
| Units `39a9c7b9-961e-4600-b35c-5854713359de` | `5d4abc40-fd8a-43f6-a382-e656c2df6281` | read, write, indicate | Units |
| Radar version `9f3f46a7-fcc2-4562-83a3-716e06a38bc7` | `9f3f46a7-fcc2-4562-83a3-716e06a38bc7` | read | Radar version |
| History 1 `9f3f46a7-fcc2-4562-83a3-716e06a38bc6` | `9f3f46a7-fcc2-4562-83a3-716e06a38bc6` | indicate | History 1 |
| History 2 `9f3f46a7-fcc2-4562-83a3-716e06a38bd1` | `9f3f46a7-fcc2-4562-83a3-716e06a38bd1` | indicate | History 2 |
| History 3 `9f3f46a7-fcc2-4562-83a3-716e06a38bd2` | `9f3f46a7-fcc2-4562-83a3-716e06a38bd2` | indicate | History 3 |
| History 4 `9f3f46a7-fcc2-4562-83a3-716e06a38bd3` | `9f3f46a7-fcc2-4562-83a3-716e06a38bd3` | indicate | History 4 |
| History 5 `9f3f46a7-fcc2-4562-83a3-716e06a38bd4` | `9f3f46a7-fcc2-4562-83a3-716e06a38bd4` | indicate | History 5 |
| Remote trigger `39a9c7b9-961e-4600-b35c-5854713359e0` | `39a9c7b9-961e-4600-b35c-5854713359e0` | read, write, indicate | Remote trigger |
| Battery `0000180f-0000-1000-8000-00805f9b34fb` | `00002a19-0000-1000-8000-00805f9b34fb` | read, notify | Battery level |
| Device information `0000180a-0000-1000-8000-00805f9b34fb` | `00002a25-0000-1000-8000-00805f9b34fb` | read | Serial number |
| Device information `0000180a-0000-1000-8000-00805f9b34fb` | `00002a28-0000-1000-8000-00805f9b34fb` | read | Software version |
| Firmware update `8d53dc1d-1db7-4cd3-868b-8a527460aa84` | `da2e7828-fbce-4e01-ae9e-261174997c48` | write, notify | Firmware update |

### Commands

| Name | Bytes (hex) or text | What it does | Evidence |
|---|---|---|---|
| `car_mode` | `31` | Measure cars. | reported |
| `ball_mode` | `30` | Measure balls. | reported |
| `use_mph` | `31` | Show miles per hour. | reported |
| `use_kmh` | `30` | Show kilometres per hour. | reported |
| `start_measuring` | `32` | Measure all the time without the trigger. | reported |
| `stop_measuring` | `30` | Stop measuring from the app. | reported |

| UUID | Name |
|---|---|
| `9f3f46a7-fcc2-4562-83a3-716e06a38bc9` | Car or ball |
| `0dd92622-b3cc-458b-9093-0e842dd41bcd` | Live speed |
| `5d4abc40-fd8a-43f6-a382-e656c2df6283` | Display |
| `5d4abc40-fd8a-43f6-a382-e656c2df6281` | Units |
| `9f3f46a7-fcc2-4562-83a3-716e06a38bc7` | Radar version |
| `9f3f46a7-fcc2-4562-83a3-716e06a38bc6` | History 1 |
| `9f3f46a7-fcc2-4562-83a3-716e06a38bd1` | History 2 |
| `9f3f46a7-fcc2-4562-83a3-716e06a38bd2` | History 3 |
| `9f3f46a7-fcc2-4562-83a3-716e06a38bd3` | History 4 |
| `9f3f46a7-fcc2-4562-83a3-716e06a38bd4` | History 5 |
| `39a9c7b9-961e-4600-b35c-5854713359e0` | Remote trigger |
| `00002a19-0000-1000-8000-00805f9b34fb` | Battery level |
| `00002a25-0000-1000-8000-00805f9b34fb` | Serial number |
| `00002a28-0000-1000-8000-00805f9b34fb` | Software version |
| `da2e7828-fbce-4e01-ae9e-261174997c48` | Firmware update |

See `device-specs/devices/foresight-mach-2-radar.yaml` for every field.

## How sure are we?

Well supported:

- The text values for mode and units.
- The order of the parts in a speed message. The five history values use the same form.

Maybes:

- The UUID of the live speed. The app leaves out its first zero, and Android accepts that. Nobody has checked it on a radar.
- The unit of the live speed.

Still unknown:

- The unit of the live speed. It probably follows the unit setting.
- The display values.

## References

No public page about this protocol was found in the research.
