# Tidbyt LED display

> **Status**: Identify-only (untested)
> **Protocol**: Wi-Fi/LAN and BLE setup
> **Manufacturer**: Tidbyt
> **Manufacturer Status**: Active

## Overview

Tidbyt is a 64 by 32 pixel LED display. This spec cannot drive one that runs the
original firmware. It explains the local way that the maker itself published: open
firmware that asks your own web server for a picture every ten seconds.

Machine-readable spec: `device-specs/devices/tidbyt-display.yaml`. Where this page and
the spec disagree, the spec wins.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes |
| Method | `ble_provisioning` |
| Passphrase protection | unknown |
| Confidence | low |

1. Set the display up with the vendor app. It wants a 2.4 GHz network.

## How sure are we?

- **Well supported:** the local way. It is in the maker's open source.
- **Maybe:** the 15 Bluetooth UUIDs. They sit in the app beside its setup code. Which is a service and which a characteristic is not known.
- **Warning from the maker:** flashing can damage the display.

## References

- [Tidbyt HDK](https://github.com/tidbyt/hdk): The maker's open firmware for both
  generations.
- [Pixlet](https://github.com/tidbyt/pixlet): The maker's tool to draw and serve
  pictures.
- [Tidbyt questions](https://tidbyt.com/pages/faq): Says what needs the phone and the
  cloud.
