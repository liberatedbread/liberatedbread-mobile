# Sevenhugs Smart Remote (SR1A)

> **Status**: Identify-only (untested; dedicated handler required)
> **Protocol**: WiFi (HTTP with a HomeKit-style encryption)
> **Manufacturer**: Sevenhugs
> **Manufacturer Status**: Shutdown

## Overview

A remote control with a touch screen, from 2018. Its cloud closed in May 2022 and took the
app with it. The remote has a web server of its own, and
[Smart Remote Rebirth](https://github.com/Ldo-fr/smart-remote-rebirth) uses it to put
your own buttons on the screen. Each button calls a web address on the home network.

New infrared codes, pointing at devices and the weather came from the cloud and are not
back.

The facts come from that project, whose author checked most of them on a remote with
firmware 0.76.4. This project has not tried them.

Machine-readable spec: `device-specs/devices/sevenhugs-smart-remote.yaml`. Where this page
and the spec disagree, the spec wins.

!!! warning "Do not reset it"
    The devices and infrared codes on the remote cannot be restored, and nobody has
    described how a reset remote gets back onto Wi-Fi without the app.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes: pair a remote that is already on the network |
| Method | `device_ui` |
| Found by | mDNS `_smart_remote._tcp.local.`, port 80, while awake |
| Passphrase protection | unknown |
| Confidence | medium (public source; not replayed) |

1. Wake the remote and start pairing. It needs about 16 seconds to answer.
2. Enter the 8-digit code from its screen within 30 to 45 seconds.

## Pairing

| Property | Value |
|----------|-------|
| Pairing required | Yes |
| Security mode | `app_layer`: HomeKit pair-setup and pair-verify, with changes |
| Bonding | `required` |
| PIN source | `device_screen` |

## Protocol Summary

| Path | Does |
|------|------|
| `/pair-setup`, `/pair-verify` | Pair, then open a session |
| `/api/settings` | Settings and the order of the screens |
| `/api/devices` | Devices on the remote |
| `/api/devices/{package_id}/setup` | Set up a screen of buttons, not encrypted |

Bodies under `/api/` are single ChaCha20-Poly1305 messages. The spec has the key
derivation and a test vector. The nonce is always the same, which is a weakness of the
firmware: use a network you trust.

## References

- [Smart Remote Rebirth](https://github.com/Ldo-fr/smart-remote-rebirth)
- [Protocol notes (French)](https://github.com/Ldo-fr/smart-remote-rebirth/blob/main/docs/PROTOCOL_AND_API.md)
