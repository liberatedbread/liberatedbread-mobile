# EcoWater and Ayla Wi-Fi setup

> **Status**: Spec Available (untested)
> **Protocol**: BLE
> **Manufacturer**: EcoWater Systems
> **Manufacturer Status**: Active

## Overview

EcoWater softeners contain an Ayla module. This page describes how that module gets its Wi-Fi details over Bluetooth. Softener values such as salt level come from the cloud and are not covered.

## Hardware

| Property | Value |
|---|---|
| Radio | Bluetooth LE and Wi-Fi |
| Advertised service | `1cf0fe66-3ecf-4d6e-a9fc-e287ab124b96`, `0000fe28-0000-1000-8000-00805f9b34fb` |

## Initial Setup

| Property | Value |
|---|---|
| Setup required | Yes |
| Method | `ble_provisioning` |
| Passphrase protection | plaintext |
| Confidence | medium |

To use the device, its serial number must still be added to an account in the vendor app.

1. Put the device in Wi-Fi setup mode. Its manual says how.
2. Connect and turn on notifications for networks and state.
3. Write 1 (as text) to the scan characteristic and read the networks.
4. Write a setup token of your choice.
5. Write the 105-byte Wi-Fi message.
6. Wait for state 5. Expect: error 0, state 5.

**Factory reset**: No reset steps were found.

**New phone or network**: Not checked. We expect that new Wi-Fi details can be given without a reset.

## Pairing

The module joins Wi-Fi without an account. Control needs one.

## Protocol Summary

| Service | Characteristic | Access | Role |
|---|---|---|---|
| Ayla device `0000fe28-0000-1000-8000-00805f9b34fb` | `00000001-fe28-435b-991a-f1b21bb9bcd0` | read | Device serial number |
| Wi-Fi setup `1cf0fe66-3ecf-4d6e-a9fc-e287ab124b96` | `1f80af6d-2b71-4e35-94e5-00f854d8f16f` | write | Scan for networks |
| Wi-Fi setup `1cf0fe66-3ecf-4d6e-a9fc-e287ab124b96` | `1f80af6e-2b71-4e35-94e5-00f854d8f16f` | read, notify | Networks |
| Wi-Fi setup `1cf0fe66-3ecf-4d6e-a9fc-e287ab124b96` | `1f80af6a-2b71-4e35-94e5-00f854d8f16f` | write | Join a network |
| Wi-Fi setup `1cf0fe66-3ecf-4d6e-a9fc-e287ab124b96` | `1f80af6c-2b71-4e35-94e5-00f854d8f16f` | read, notify | State |
| Connectivity `fce3ec41-59b6-4873-ae36-fab25bd59adc` | `7e9869ed-4db3-4520-88ea-1c21ef1ba834` | write | Setup token |

### Commands

| Name | Bytes (hex) or text | What it does | Evidence |
|---|---|---|---|
| `scan_wifi` | `31` | Look for networks. | reported |

The message to join a network has 105 bytes:

| Place | Value |
|---|---|
| bytes 0-31 | Wi-Fi name, then zeros |
| byte 32 | Length of the name |
| bytes 33-38 | Zeros |
| bytes 39-102 | Password, then zeros |
| byte 103 | Length of the password |
| byte 104 | Security, 0 none, 1 WEP, 2 WPA, 3 WPA2, 4 WPA3 |

| UUID | Name |
|---|---|
| `00000001-fe28-435b-991a-f1b21bb9bcd0` | Device serial number |
| `1f80af6d-2b71-4e35-94e5-00f854d8f16f` | Scan for networks |
| `1f80af6e-2b71-4e35-94e5-00f854d8f16f` | Networks |
| `1f80af6a-2b71-4e35-94e5-00f854d8f16f` | Join a network |
| `1f80af6c-2b71-4e35-94e5-00f854d8f16f` | State |
| `7e9869ed-4db3-4520-88ea-1c21ef1ba834` | Setup token |

See `device-specs/devices/ecowater-ayla-wifi-setup.yaml` for every field.

## How sure are we?

Well supported:

- The setup messages. The app contains the setup library of the module maker, and it is easy to read.

Maybes:

- That other brands with Ayla modules work the same way.

Still unknown:

- The softener values. They come from the cloud.
- Local control over the home network.

## References

No public page about this protocol was found in the research.
