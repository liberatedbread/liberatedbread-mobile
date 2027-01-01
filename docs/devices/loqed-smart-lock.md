# LOQED Touch and Pure smart locks

> **Status**: Spec Available (untested)
> **Protocol**: Wi-Fi (HTTP) / BLE
> **Manufacturer**: LOQED (Shelly)
> **Manufacturer Status**: Active

## Overview

A motor lock on the inside of a door. Its bridge has a local web API that the maker documents, and
the lock itself talks Bluetooth. Both need keys from the maker's web page.

!!! danger "Front door"
    `OPEN` also pulls the latch. Keep the keys secret: calls to the bridge are not encrypted.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes |
| Method | `cloud_account` |
| Confidence | medium |

**Factory reset** (not tried here):

1. Take off the inside handle, the metal cover and the black cover.
2. Hold the reset button above the wide connector for 5 seconds, until the white light flashes.
3. Wait until the light stays on. This takes up to 30 seconds.
1. Hold the reset button on the front for 5 seconds, with a pen.
2. Wait until the light stays on.

Removes settings, keys and schedules.

## Pairing

Pairing required: No. Security mode: `app_layer`. No Bluetooth bond was seen in the app. The lock sends a challenge and every message is encrypted with the key.

## Protocol Summary

| UUID | Name | Properties |
|------|------|-----------|
| `bdce0001-e90d-4685-b89d-5578cd199a9f` | Lock | service |
| `bdce0101-e90d-4685-b89d-5578cd199a9f` | Phone to lock | write |
| `bdce0102-e90d-4685-b89d-5578cd199a9f` | Lock to phone | indicate |

### Bridge

List, add and remove webhooks at `/webhooks`. Each call has a `TIMESTAMP` and a `HASH` header. The
bridge then posts JSON to your address when the lock moves. Numbers inside the hash have the high
byte first.

`GET /status` gives the state without a signature. `GET /to_lock?command_signed_base64=…` moves the
lock. The command is 53 bytes, as Base64 and then percent-encoded:

| Bytes | Value |
|-------|-------|
| 8 | zero |
| 2 | `02 07` |
| 8 | time in seconds, high byte first |
| 32 | HMAC-SHA256 with the decoded command key, over `02 07`, time, key number, `01`, action |
| 1 | key number |
| 1 | `01` |
| 1 | action: 1 open, 2 day lock, 3 night lock |

### Bluetooth

Send the key number in the clear, answer the 4-byte challenge, then ask for the state or for a
change. Each block is AES-CBC with its own IV.

See `device-specs/devices/loqed-smart-lock.yaml` for the full machine-readable spec.

## How sure are we?

- **Well supported**: the bridge's webhooks, status fields and hashes, which the maker documents
- **Well supported**: the Bluetooth service and message form, from the vendor app
- **Well supported**: the status call and the signed lock command, from the client behind Home Assistant
- **Maybe**: the Bluetooth door numbers 1 to 3
- **Maybe**: LOQED Pure and its gateway may lack the bridge API

- **Unknown**: What LOQED Pure's gateway offers on the network.
- **Not tested**: none of this was run on a device by this project.

## References

- [LOQED local bridge API](https://support.loqed.com/en/articles/6127856-loqed-local-bridge-api-integration)
- [Home Assistant LOQED](https://www.home-assistant.io/integrations/loqed/)
- [mikewoudenberg/loqedAPI](https://github.com/mikewoudenberg/loqedAPI)
