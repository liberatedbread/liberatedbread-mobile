# Baseus Security X1 Pro

> **Status**: Spec Available (untested)
> **Protocol**: Wi-Fi, PPPP over UDP with a private frame
> **Manufacturer**: Baseus
> **Manufacturer Status**: Active

## Overview

A battery and solar camera for outdoors with two lenses and a motor. Phone and camera
talk directly over UDP. But the password for that comes from the vendor's cloud, so a
new client cannot do without the account.

The carrier is the same as in many cheap cameras. See
[PPPP cameras](pppp-p2p-camera.md).

The machine-readable spec is
[`baseus-x1-pro.yaml`](https://github.com/liberatedbread/liberatedbread-protocol-specs/blob/main/device-specs/devices/baseus-x1-pro.yaml).

## Hardware

| Property | Value |
|----------|-------|
| Model | S00035 |
| Wi-Fi | 2.4 GHz |
| Picture | Two lenses, each 2560 by 1440 |
| Power | Battery with a solar panel, USB 5 V |

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes |
| Method | `cloud_account` |
| Passphrase protection | `unknown` |
| Confidence | Low |

Use the vendor app and an account. The camera has a Sync button. The app sends the Wi-Fi details over Bluetooth.

**Factory reset:** The user guide has no reset steps.

## Pairing

| Property | Value |
|----------|-------|
| Pairing required | Yes |
| Security mode | `app_layer` |
| Bonding | `none` |
| Confidence | Low |

Owner account in the cloud, then a login with the P2P password on the local link.

## Protocol Summary

Inside the carrier's data packets there are frames with a 24-byte head, little-endian:

| Offset | Size | Meaning |
|---|---|---|
| 0 | 4 | `0x55AA55AA` to the camera, that or `0x55BB55BB` from it |
| 4 | 1 | Version, and encryption type in the low four bits |
| 5 | 1 | `0xD2` command, 1 or 2 video |
| 6 | 2 | Frame number |
| 8 | 2 | Number of packets |
| 10 | 2 | This packet, from 1 |
| 12 | 2 | Payload length |
| 14 | 2 | Command |
| 16 | 8 | Time |

Commands are JSON: 1 logs in, 2 opens the video, 3 closes it, 387 turns the camera. The
login holds the MD5 of `username:random:password`. Encryption type 1 is AES-128-ECB, with
the MD5 of the P2P password and `xmitech` as the key.

## How sure are we?

- **Well supported:** the frame, the login and the cipher. The vendor app and two open
  clients agree. We checked them with made-up data only.
- **Fuzzy:** that an X1 Pro does the same as the cameras those clients were made for.
  One owner says so. The IV for encryption types 4 and 5 comes from a client for the S1.
- **Not known:** what it announces over Bluetooth or the network, which channel is which
  lens, and what the turn numbers mean. So the spec has no search rule.

The worked examples are checked by
[`test_baseus_x1_pro_spec.py`](https://github.com/liberatedbread/liberatedbread-protocol-specs/blob/main/tests/test_baseus_x1_pro_spec.py).

## References

- [baseus-cam-bridge](https://github.com/pickeld/baseus-cam-bridge). Shows the picture of Baseus cameras in other software. Needs the owner's account.
- [baseus-security-ha](https://github.com/gazirov/baseus-security-ha). Research and a client for the Baseus S1.
- [X1 Pro user guide](https://m.media-amazon.com/images/I/A1nOyfMb1RL.pdf). X1 Pro (S00035). Charging and mounting. No reset steps.
- [Baseus Security app](https://security.baseus.com/pages/download). The vendor's download page.
