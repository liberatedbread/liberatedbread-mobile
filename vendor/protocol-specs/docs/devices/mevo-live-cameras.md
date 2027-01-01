# Mevo Live Streaming Cameras

> **Status**: Identify-only (untested)
> **Protocol**: BLE and Wi-Fi
> **Manufacturer**: Mevo (Logitech)
> **Manufacturer Status**: Active

## Overview

Live streaming cameras. Bluetooth is for finding and setting up the camera; control is JSON over TCP port 38000. The JSON commands are known. How a message starts and ends on TCP is not.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes, to join your network |
| Method | `ble_provisioning` |
| Confidence | medium (not tried by this project) |

Send the `configure_sta` command over Bluetooth with the network name and password.

## Pairing

No Bluetooth pairing was found in the sources.

## Protocol Summary

| Service | Characteristic | Use |
|---|---|---|
| `ee6d76ba-a90b-415b-9e0d-fd86f6442452` | `366dd9b4-3de2-4de9-87e9-db62f47c0bb0` | Commands |
| `ee6d76ba-a90b-415b-9e0d-fd86f6442452` | `085a3459-728e-4aa3-b969-8f8b5ba6a673` | Answers |
| `ee6d76ba-a90b-415b-9e0d-fd86f6442452` | `04450f34-b3fd-453a-abc9-3a9d1ea4d30d` | Firmware |
| `ee6d76ba-a90b-415b-9e0d-fd86f6442452` | `114bce3c-fc95-4a1d-9342-974b19983aa2` | Serial number |
| `ee6d76ba-a90b-415b-9e0d-fd86f6442452` | `7525ad49-c446-46b1-b700-5006ced77ea3` | Wi-Fi state |
| `ee6d76ba-a90b-415b-9e0d-fd86f6442452` | `0f07a62b-2c3b-461f-a5b7-24aa656f541c` | Streaming and recording state |

On the network a camera announces itself as `_ls-cameraman._tcp`.

### Messages

Every command is JSON with its name in `command`, such as `{"command":"ping"}`. Over Bluetooth:

1. Read the command characteristic until it says `RDY`.
2. Write `CMD`, the JSON and `EOC`.
3. The answer comes as `RSP`, the JSON in pieces, and `EOR`. Answer `RSP` and every piece with `ACK` and
   the number of characters so far (2 bytes, high byte first), and `EOR` with `EOR`.

The spec lists the commands and their fields.

## How sure are we?

The UUIDs and port are clear in the app. So are the JSON names. Without the way messages are separated on TCP, a client can recognise a camera but not yet control it over Wi-Fi.

Not known yet:

- How messages are separated on port 38000.
- Which service holds which characteristic.

See `device-specs/devices/mevo-live-cameras.yaml` for the full spec.
