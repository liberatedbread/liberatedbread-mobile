# Moen Flo and Smart Water Devices (Bluetooth setup)

> **Status**: Identify-only (untested)
> **Protocol**: BLE
> **Manufacturer**: Moen
> **Manufacturer Status**: Active

## Overview

Moen water devices that take the home Wi-Fi details over Bluetooth. The messages are encrypted with a key that the Moen cloud gives out, so without that key a client can only find the device. Everything after setup goes through the Moen cloud.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes |
| Method | `ble_provisioning` |
| Confidence | medium (not tried by this project) |

1. Flo Shutoff: with the VALVE light solid green, hold Reset for 5 to 10 seconds, until the STATUS light blinks.
2. Read the serial number (the advertised name) and the activation code (manufacturer data). Get the key from the Moen cloud with them.
3. Connect, turn on notifications on both characteristics and say hello.
4. Ask for the network list, then send the network name and the password.

**Hard reset.** Flo Shutoff: hold Reset for 20 seconds, until the STATUS light blinks fast. Flo Detector: hold the
button under the battery until the light blinks blue, then hold it again until the light turns purple.

## Pairing

No Bluetooth bond. The app uses its own encryption.

## Protocol Summary

| Service | Characteristic | Use |
|---|---|---|
| `bc0bf6e9-4444-4819-9919-9e1c33a645a3` | `454fdf3c-9321-4ca7-abdf-dd72d813fe8a` | Commands, encrypted |
| `bc0bf6e9-4444-4819-9919-9e1c33a645a3` | `bada5132-7fb0-4784-8687-5acda1c6b8bd` | Network list, not encrypted |

The cloud gives an AES-256 key and a ticket. The client sends `00` and the ticket. The device answers `00`, a 6-byte
counter and an encrypted block. Each later command is `01` and an AES-256-CCM block with an 8-byte tag.

| Command, before encryption | What it does |
|---|---|
| `02 ...` | Look for networks |
| `03 <name>` | Network name |
| `04 <password>` | Network password |
| `06` | Ask for the state |
| `07` | Forget the network |
| `08` | Ask for the stored network |

The nonce, the status codes and the network list are in the spec.

The Flo Detector and some other products do not use this. They open their own Wi-Fi network for setup.

## How sure are we?

The encryption, the commands and the network list are clear in the app. Nobody has tried them without the app.

Not known yet:

- Which product is the second line in the app.
- The company id in the advertisement.
- Layout of the answers to the state and stored-network questions.

See `device-specs/devices/moen-flo.yaml` for the full spec.
