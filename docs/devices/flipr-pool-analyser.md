# Flipr pool analyser

> **Status**: Spec Available (untested)
> **Protocol**: BLE
> **Manufacturer**: CTAC-Tech (Flipr)
> **Manufacturer Status**: Active

## Overview

Flipr floats in a pool and measures the water. Over Bluetooth you can start a measurement, change its mode and read raw bytes. We cannot yet turn those bytes into pH or temperature.

## Hardware

| Property | Value |
|---|---|
| Radio | Bluetooth LE and Wi-Fi |
| Bluetooth name | `Flipr 0…`, `Flipr HUB…` |
| Advertised service | `0000e302-0000-1000-8000-00805f9b34fb`, `a9d7166a-d72e-40a9-a002-48044cc30100` |

## Initial Setup

| Property | Value |
|---|---|
| Setup required | Yes |
| Method | `ble_provisioning` |
| Passphrase protection | unknown |
| Confidence | low |

The sensor itself only needs Bluetooth. Register it in the vendor app to see values.

1. Plug in the gateway.
2. Write the Wi-Fi name to 9500 and the password to 9501.
3. Read the state from 9506.

**Factory reset**: No reset steps were found.

**New phone or network**: Not checked. We expect that new Wi-Fi details can be given without a reset.

## Pairing

No pairing step was seen in the code we read. It may still happen on a real device.

## Protocol Summary

| Service | Characteristic | Access | Role |
|---|---|---|---|
| Measurements `0000e302-0000-1000-8000-00805f9b34fb` | `00000006-0000-1000-8000-00805f9b34fb` | read | Measurement |
| Device `0000f906-0000-1000-8000-00805f9b34fb` | `000007c1-0000-1000-8000-00805f9b34fb` | read | Device information |
| Device `0000f906-0000-1000-8000-00805f9b34fb` | `0000549d-0000-1000-8000-00805f9b34fb` | read | Battery |
| Device `0000f906-0000-1000-8000-00805f9b34fb` | `000073b4-0000-1000-8000-00805f9b34fb` | read, write | Mode |
| Device `0000f906-0000-1000-8000-00805f9b34fb` | `0000940d-0000-1000-8000-00805f9b34fb` | write | Measure now |
| Hub `a9d7166a-d72e-40a9-a002-48044cc30100` | `a9d7166a-d72e-40a9-a002-48044cc30101` | write | Start |
| Hub `a9d7166a-d72e-40a9-a002-48044cc30100` | `a9d7166a-d72e-40a9-a002-48044cc30102` | notify | Answers |
| Hub `a9d7166a-d72e-40a9-a002-48044cc30100` | `a9d7166a-d72e-40a9-a002-48044cc30103` | write | Requests |

### Commands

| Name | Bytes (hex) or text | What it does | Evidence |
|---|---|---|---|
| `sleep` | `00` | Put the sensor to sleep. | reported, advanced |
| `normal` | `01` | Normal mode. The app also uses this to start a new sensor. | reported |
| `eco` | `02` | Saves battery. | reported |
| `boost` | `03` | Measures more often. | reported, advanced |
| `measure_now` | `01` | Take a measurement. | reported |

| UUID | Name |
|---|---|
| `00000006-0000-1000-8000-00805f9b34fb` | Measurement |
| `000007c1-0000-1000-8000-00805f9b34fb` | Device information |
| `0000549d-0000-1000-8000-00805f9b34fb` | Battery |
| `000073b4-0000-1000-8000-00805f9b34fb` | Mode |
| `0000940d-0000-1000-8000-00805f9b34fb` | Measure now |
| `a9d7166a-d72e-40a9-a002-48044cc30101` | Start |
| `a9d7166a-d72e-40a9-a002-48044cc30102` | Answers |
| `a9d7166a-d72e-40a9-a002-48044cc30103` | Requests |

Gateway: `9500` Wi-Fi name, plain text; `9501` Wi-Fi password, plain text; `9505` Version; `9506` State.

Battery: 16 bits, low byte first. Percent is raw x 100 / 3600.

Hub: write `01` to `...0101`, then send CBOR maps to `...0103`. `{w:1,h:10,t:10}` scans for
networks. `{w:3,r:name,b:bssid,q:security,m:password,g:-1}` joins one.

See `device-specs/devices/flipr-pool-analyser.yaml` for every field.

## How sure are we?

Well supported:

- The mode values and the start of a measurement. They are plain in the app.
- The gateway takes the Wi-Fi name and password as plain text.

Maybes:

- In which service the mode and battery sit.
- What the raw bytes mean.

Still unknown:

- The layout of a measurement (temperature, pH, redox).
- How the hub switches equipment. Only its Wi-Fi setup was found.

## References

No public page about this protocol was found in the research.
