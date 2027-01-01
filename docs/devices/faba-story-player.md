# FABA+ story player

> **Status**: Identify-only (untested)
> **Protocol**: BLE
> **Manufacturer**: Maikii (FABA)
> **Manufacturer Status**: Active

## Overview

FABA+ is a story player for children. The app sets it up over Bluetooth with short JSON messages. After that, settings and stories go through FABA's cloud.

## Hardware

| Property | Value |
|---|---|
| Radio | Bluetooth LE and Wi-Fi |

## Initial Setup

| Property | Value |
|---|---|
| Setup required | Yes |
| Method | `ble_provisioning` |
| Passphrase protection | none, readable text |
| Confidence | medium |

The setup needs a key that FABA's cloud gives to the account, so the vendor app is the usual way.

**Factory reset**: No reset steps were found.

**New phone or network**: Not checked. We expect that new Wi-Fi details can be given without a reset.

## Pairing

The app asks for no pairing.

## Protocol Summary

Find it by a name that starts with `FABA`, or by service `0054` or `0075`. All values are JSON.

| Characteristic | Use |
|---|---|
| `0001` | Information, with the MAC address and version |
| `0002` | Status and error |
| `0003` | Write the Wi-Fi details |
| `0004`, `0005` | The networks it sees, in two parts |
| `fe01` | Requests to the module inside |
| `ff01`, `ff02` | Its answers, in two parts |

See `device-specs/devices/faba-story-player.yaml` for every field.

## How sure are we?

Well supported:

- The name, the services, the characteristics and the setup message. All are in the app's program.

Maybes:

- Requests to the module (`fe01`). The app has the code but does not seem to use it.

Still unknown:

- Which model uses which service.
- Whether it joins Wi-Fi without a valid key.
- How stories reach the speaker.

## References

No public page about this protocol was found in the research.
