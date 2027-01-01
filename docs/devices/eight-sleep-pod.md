# Eight Sleep Pod

> **Status**: Spec Available (untested)
> **Protocol**: BLE
> **Manufacturer**: Eight Sleep
> **Manufacturer Status**: Active

## Overview

The Pod has a Bluetooth interface with JSON texts compressed with gzip. The control commands are also encrypted, with a key from the Eight Sleep cloud. You need the account once to get it. The vendor app uses it for Wi-Fi setup and as a way in when the cloud is not there: temperature, alarm stop, snooze and base position.

!!! warning "It heats a bed and can move it"
    Heat can harm people who cannot feel it or cannot move away. The base can trap hands and pets.

## Hardware

| Property | Value |
|---|---|
| Radio | Bluetooth LE and Wi-Fi |
| Advertised service | `093b30d3-2d5b-4960-b561-852829ab91b1` |

## Initial Setup

| Property | Value |
|---|---|
| Setup required | Yes |
| Method | `ble_provisioning` |
| Passphrase protection | plaintext |
| Confidence | medium |

The control commands need a key from the cloud, so the Pod must be linked to an account first.

1. Plug in the Pod and wait for its light.
2. Connect and read the product information. Expect: JSON with deviceId and label.
3. Write the Wi-Fi name and password to the Wi-Fi setup characteristic.
4. Read the same characteristic until it is connected. Expect: JSON with connectivity and status.

**Factory reset**: No reset steps were found.

**New phone or network**: Not checked. We expect that new Wi-Fi details can be given without a reset.

## Pairing

No pairing step was seen in the code we read. It may still happen on a real device.

## Protocol Summary

| Service | Characteristic | Access | Role |
|---|---|---|---|
| Pod `093b30d3-2d5b-4960-b561-852829ab91b1` | `a2804b7e-59ca-42a4-b536-8ca9920ef55a` | read | Product information |
| Pod `093b30d3-2d5b-4960-b561-852829ab91b1` | `d1f7efde-777f-4a58-b790-420ca77ac786` | read | Wi-Fi networks |
| Pod `093b30d3-2d5b-4960-b561-852829ab91b1` | `b52828ba-1af4-4e12-bc17-aeed13c743e5` | read, write | Wi-Fi setup |
| Pod `093b30d3-2d5b-4960-b561-852829ab91b1` | `969d8747-18f2-417b-8a33-476ec02039e2` | write | Set temperature |
| Pod `093b30d3-2d5b-4960-b561-852829ab91b1` | `969d8747-18f2-417b-8a33-476ec02039e3` | read | Temperature state |
| Pod `093b30d3-2d5b-4960-b561-852829ab91b1` | `2d36f58e-dc35-4010-9916-d01a578ed248` | write | Move the base |
| Pod `093b30d3-2d5b-4960-b561-852829ab91b1` | `2d36f58e-dc35-4010-9916-d01a578ed249` | read | Base state |
| Pod `093b30d3-2d5b-4960-b561-852829ab91b1` | `fff48556-44db-4e7f-8b2d-bf061eedeea2` | write | Stop the base |
| Pod `093b30d3-2d5b-4960-b561-852829ab91b1` | `3d0862b7-1c4d-4c0d-bc84-89072a14abd9` | write | Stop the alarm |
| Pod `093b30d3-2d5b-4960-b561-852829ab91b1` | `572686dd-ca27-41c1-9e70-4723cc9e5f80` | write | Snooze |
| Pod `093b30d3-2d5b-4960-b561-852829ab91b1` | `2e863e0b-2a4c-4860-a668-2e0ec1d7808f` | write | Stop the sound |
| Pod `093b30d3-2d5b-4960-b561-852829ab91b1` | `a50b3a49-0582-4277-8c4d-46e1fa857a6a` | read | Device token |
| Pod `093b30d3-2d5b-4960-b561-852829ab91b1` | `0b96f4ca-642a-41e1-9b3f-3b2112693bef` | read | Sound state |
| Pod `093b30d3-2d5b-4960-b561-852829ab91b1` | `f2642ccf-7b59-40f7-9530-7fdf25124e6d` | read | Update progress |
| Pod `093b30d3-2d5b-4960-b561-852829ab91b1` | `506e9e4a-4d88-4a4a-89e6-160db4539da2` | read | Water filling |
| Moving base `0000ffe0-0000-1000-8000-00805f9b34fb` | `0000ffe1-0000-1000-8000-00805f9b34fb` | write_without_response | Base command |

### Message frames

| Used for | Form |
|---|---|
| Device token | Plain JSON |
| Product information, Wi-Fi networks, Wi-Fi setup, update progress | JSON compressed with gzip |
| Control commands | `01`, 4-byte random number (little-endian), 12-byte nonce, 16-byte tag, ciphertext |
| State reads (temperature, base, sound, water) | `01`, 12-byte nonce, 16-byte tag, ciphertext |
| Emergency flat | Raw bytes |

The ciphertext is gzip JSON locked with AES-GCM. The app reads the device token, sends its nonce to
the cloud, and gets the key as Base64 text with an end time.

### Commands

| Name | Bytes (hex) or text | What it does | Evidence |
|---|---|---|---|
| `set_wifi` | JSON, see the spec | Give the Wi-Fi details. | reported, advanced |
| `left_level` | JSON, see the spec | Set the left side level. | hypothesis, advanced |
| `right_level` | JSON, see the spec | Set the right side level. | hypothesis, advanced |
| `solo_level` | JSON, see the spec | Set the whole bed level. | hypothesis, advanced |
| `left_off` | JSON, see the spec | Turn the left side off. | reported |
| `right_off` | JSON, see the spec | Turn the right side off. | reported |
| `solo_off` | JSON, see the spec | Turn the whole bed off. | reported |
| `set_angles` | JSON, see the spec | Move the base. | hypothesis, advanced |
| `stop_base` | JSON, see the spec | Stop the base now. | reported |
| `dismiss_alarm` | JSON, see the spec | Stop the alarm on one side. | reported |
| `snooze` | JSON, see the spec | Snooze the alarm on one side. | reported |
| `stop_audio` | JSON, see the spec | Stop the sound. | reported |
| `emergency_flat` | `ff ff ff ff 05 00 00 00 3b 96 d3` | Put the base flat. | reported, advanced |

See `device-specs/devices/eight-sleep-pod.yaml` for every field.

## How sure are we?

Well supported:

- The characteristics and the JSON keys. They are in the app.

Maybes:

- If the Pod takes control commands without encryption. The app does not send them that way.
- The range of the level, and the units of the angles.

Still unknown:

- The range of the level value over Bluetooth.
- How long the key from the cloud lasts.
- How to reset the Pod.

## References

- [throwaway31265/free-sleep](https://github.com/throwaway31265/free-sleep)
