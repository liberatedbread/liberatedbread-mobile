# Firewalla setup over Bluetooth

> **Status**: Spec Available (untested)
> **Protocol**: BLE
> **Manufacturer**: Firewalla
> **Manufacturer Status**: Active

## Overview

Firewalla boxes have a Bluetooth side for setup and repair. The spec lists every channel and the shape of two messages. It does not give you a full setup without the app.

## Hardware

| Property | Value |
|---|---|
| Radio | Bluetooth LE and Wi-Fi |
| Bluetooth name | `Firewalla Gold`, `FirewallaXG`, `FirewallaGM`, `FirewallaP`, `FirewallaO`, `FirewallaAP` |
| Advertised service | `ed4cc6a8-3fcf-4b2b-a15a-157fa8a70a6b`, `ed4cc6a8-3fcf-4b2b-a15a-157fa8a70a8b` |

## Initial Setup

| Property | Value |
|---|---|
| Setup required | Yes |
| Method | `ble_provisioning` |
| Passphrase protection | unknown |
| Confidence | low |

One way of saving settings needs a signed licence. The signing key is not part of this spec. Use the vendor app for setup.

1. Connect the box to power and to the modem.
2. Connect over Bluetooth and turn on notifications.
3. Read the settings with the message in protocol_details.

**Factory reset**: No reset steps were found.

**New phone or network**: Not checked. We expect that new Wi-Fi details can be given without a reset.

## Pairing

The messages carry a token. Where it comes from is not in our notes.

## Protocol Summary

| Service | Characteristic | Access | Role |
|---|---|---|---|
| Pairing `ed4cc6a8-3fcf-4b2b-a15a-157fa8a70a6b` | `ed4cc6a8-3fcf-4b2b-a15a-157fa8a70a6c` | read, write, notify | Pairing |
| Mode `ed4cc6a8-3fcf-4b2b-a15a-157fa8a70a2b` | `ed4cc6a8-3fcf-4b2b-a15a-157fa8a70a2c` | read, write, notify | Router or bridge mode |
| Internet side `ed4cc6a8-3fcf-4b2b-a15a-157fa8a70a0b` | `ed4cc6a8-3fcf-4b2b-a15a-157fa8a70a0c` | read, notify | Internet status |
| Restart `ed4cc6a8-3fcf-4b2b-a15a-157fa8a70a9b` | `ed4cc6a8-3fcf-4b2b-a15a-157fa8a70a9c` | read, write, notify | Restart |
| Network `ed4cc6a8-3fcf-4b2b-a15a-157fa8a70a8b` | `ed4cc6a8-3fcf-4b2b-a15a-157fa8a70a8c` | read, write, notify | Network status and settings |
| Reset `ed4cc6a8-3fcf-4b2b-a15a-157fa8a70a5b` | `ed4cc6a8-3fcf-4b2b-a15a-157fa8a70a5c` | write | Reset |
| Credentials `ed4cc6a8-3fcf-4b2b-a15a-157fa8a70a7b` | `ed4cc6a8-3fcf-4b2b-a15a-157fa8a70a7c` | read, write, notify | Credentials |
| Debug `ed4cc6a8-3fcf-4b2b-a15a-157fa8a70aab` | `ed4cc6a8-3fcf-4b2b-a15a-157fa8a70aac` | read, write, notify | Debug |
| Wi-Fi `ed4cc6a8-3fcf-4b2b-a15a-157fa8a70abb` | `ed4cc6a8-3fcf-4b2b-a15a-157fa8a70abc` | read, notify | Wi-Fi networks in range |
| Wi-Fi `ed4cc6a8-3fcf-4b2b-a15a-157fa8a70abb` | `ed5cc6a8-3fcf-4b2b-a15a-157fa8a70abd` | write | Choose a Wi-Fi network |
| Internet check `ed4cc6a8-3fcf-4b2b-a15a-157fa8a70adb` | `ed4cc6a8-3fcf-4b2b-a15a-157fa8a70adc` | read, notify | Is the internet there |
| Internet check `ed4cc6a8-3fcf-4b2b-a15a-157fa8a70adb` | `ed4cc6a8-3fcf-4b2b-a15a-157fa8a70aec` | read, notify | Network ports |
| Ports, short form `ed4cc6a8-3fcf-4b2b-a15a-157fa8a70ae0` | `ed4cc6a8-3fcf-4b2b-a15a-157fa8a70ae1` | read, notify | Ports, short form |
| Access point `0000180a-0000-1000-8000-00805f9b34fb` | `ed4cc6a8-3fcf-4b2b-a15a-157fa8a70a2d` | read | Access point information |
| Access point `0000180a-0000-1000-8000-00805f9b34fb` | `ed4cc6a8-3fcf-4b2b-a15a-157fa8a70a2e` | read, write, notify | Access point service |

| UUID | Name |
|---|---|
| `ed4cc6a8-3fcf-4b2b-a15a-157fa8a70a6c` | Pairing |
| `ed4cc6a8-3fcf-4b2b-a15a-157fa8a70a2c` | Router or bridge mode |
| `ed4cc6a8-3fcf-4b2b-a15a-157fa8a70a0c` | Internet status |
| `ed4cc6a8-3fcf-4b2b-a15a-157fa8a70a9c` | Restart |
| `ed4cc6a8-3fcf-4b2b-a15a-157fa8a70a8c` | Network status and settings |
| `ed4cc6a8-3fcf-4b2b-a15a-157fa8a70a5c` | Reset |
| `ed4cc6a8-3fcf-4b2b-a15a-157fa8a70a7c` | Credentials |
| `ed4cc6a8-3fcf-4b2b-a15a-157fa8a70aac` | Debug |
| `ed4cc6a8-3fcf-4b2b-a15a-157fa8a70abc` | Wi-Fi networks in range |
| `ed5cc6a8-3fcf-4b2b-a15a-157fa8a70abd` | Choose a Wi-Fi network |
| `ed4cc6a8-3fcf-4b2b-a15a-157fa8a70adc` | Is the internet there |
| `ed4cc6a8-3fcf-4b2b-a15a-157fa8a70aec` | Network ports |
| `ed4cc6a8-3fcf-4b2b-a15a-157fa8a70ae1` | Ports, short form |
| `ed4cc6a8-3fcf-4b2b-a15a-157fa8a70a2d` | Access point information |
| `ed4cc6a8-3fcf-4b2b-a15a-157fa8a70a2e` | Access point service |

Messages are JSON. A long text is cut in parts marked `begin` and `end`. A long answer comes in several reads; join field `m` until it is empty.

See `device-specs/devices/firewalla-ble-setup.yaml` for every field.

## How sure are we?

Well supported:

- The UUIDs and what each is for. The app has names for all of them.

Maybes:

- The read, write and notify flags. We set them from the purpose of each channel.
- The token. It is probably the licence code on the label of the box.

Still unknown:

- The signed text inside saved settings.
- The fields of most answers.

## References

No public page about this protocol was found in the research.
