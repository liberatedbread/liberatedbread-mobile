# Dreo Wi-Fi setup

> **Status**: Spec Available (untested)
> **Protocol**: BLE
> **Manufacturer**: Dreo
> **Manufacturer Status**: Active

## Overview

Dreo fans, heaters and humidifiers are set up over Bluetooth and then controlled through the cloud. This page covers the Bluetooth part. Some models can also be controlled over Bluetooth.

## Hardware

| Property | Value |
|---|---|
| Radio | Bluetooth LE and Wi-Fi |
| Advertised service | `5348` or `4342`. Older devices advertise only a name starting `dreo` |
| Setup service, after connecting | `0000ffff-0000-1000-8000-00805f9b34fb` |

## Initial Setup

| Property | Value |
|---|---|
| Setup required | Yes |
| Method | `ble_provisioning` |
| Passphrase protection | plaintext |
| Confidence | low |

The server addresses come from the cloud account. Whether a device accepts other addresses was not tried.

1. Put the device in Wi-Fi setup mode. The manual of each model says how.
2. Connect and turn on notifications.
3. Ask for the device information, then for the Wi-Fi networks.
4. Send the server addresses and the user number with `pd`.
5. Send the Wi-Fi name and password with `cw`. Expect: progress in `cw`, then the result in `cf`.

**Factory reset**: No reset steps were found.

**New phone or network**: Not checked. We expect that new Wi-Fi details can be given without a reset.

## Pairing

The device belongs to an account.

## Protocol Summary

| Service | Characteristic | Access | Role |
|---|---|---|---|
| Setup `0000ffff-0000-1000-8000-00805f9b34fb` | `00009b01-0000-1000-8000-00805f9b34fb` | write | Requests |
| Setup `0000ffff-0000-1000-8000-00805f9b34fb` | `00009b02-0000-1000-8000-00805f9b34fb` | notify | Answers |
| Setup `0000ffff-0000-1000-8000-00805f9b34fb` | `00009b03-0000-1000-8000-00805f9b34fb` | write | Requests, other models |
| Setup `0000ffff-0000-1000-8000-00805f9b34fb` | `00009b04-0000-1000-8000-00805f9b34fb` | notify | Answers, other models |
| Firmware update `1d14d6ee-fd63-4fa1-bfa4-8f47b42119f0` | `00009a02-0000-1000-8000-00805f9b34fb` | write | Update channel 9a02 |
| Firmware update `1d14d6ee-fd63-4fa1-bfa4-8f47b42119f0` | `00009a03-0000-1000-8000-00805f9b34fb` | write | Update channel 9a03 |
| Firmware update `1d14d6ee-fd63-4fa1-bfa4-8f47b42119f0` | `00009a04-0000-1000-8000-00805f9b34fb` | write | Update channel 9a04 |

| Message | Use |
|---|---|
| `rd` | Device information. The answer is `ri` |
| `ds` | Ask for the state. It comes in `up` |
| `bc` | Ask for a token. The answer `at` has d.etk |
| `aq` | Ask for an identity key. The answer is `ek` |
| `pd` | Server addresses and user number |
| `cw` | Join Wi-Fi: d.s name, d.p password, d.a security, d.c channel |
| `cf` | Result of `cw` |
| `cc` | Control over Bluetooth, a map in d.c |
| `rw` | Scan for Wi-Fi. d is {t: 300, o: [1 to 13]}, the time and the channels. The answer `wl` has d.l, a list with s as the name |
| `iv` | Send the decrypted token, in d.tk. The answer is `as` |
| `st` | Set the clock, d.t in seconds since 1970 |
| `fi` | Firmware information, written to 9a02 |

See `device-specs/devices/dreo-wifi-setup.yaml` for every field.

## How sure are we?

Well supported:

- The message types, the keys and the direction of each channel. They are in the app.

Maybes:

- Control over Bluetooth. The message is known, but not the setting names for each model.

Still unknown:

- Where the key for the token comes from.
- The protocol of older devices.
- Any control over the home network.

## References

- [JeffSteinbok/hass-dreo](https://github.com/JeffSteinbok/hass-dreo)
