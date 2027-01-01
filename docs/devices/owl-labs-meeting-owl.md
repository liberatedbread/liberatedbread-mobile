# Owl Labs Meeting Owl

> **Status**: Identify only (untested)
> **Protocol**: BLE
> **Manufacturer**: Owl Labs
> **Manufacturer Status**: Active

## Overview

Conference cameras. They work as a plain USB camera and speaker with no setup. Bluetooth is used for Wi-Fi setup and registration. This entry only names the device, because we could not tell which number does what.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | Connect directly |
| Confidence | low |

**Factory reset**: In the Meeting Owl app, connect to the Owl, open its settings and choose to reset it.

## Pairing

The sources do not show whether the device asks for a bond.

## Protocol Summary

| UUID | Name | Properties |
|------|------|-----------|
| `39d6b333-adad-45c8-b6ee-eac6c4cd0000` | **Meeting Owl service family** | |

The full machine-readable spec is `device-specs/devices/owl-labs-meeting-owl.yaml`.

## How sure are we?

**Well supported** (not run on hardware by us):

- The family of numbers, read from the app.

**Maybes**:

- That 0000 is the advertised service.
- That the Owl runs a web server on port 3312 of its own Wi-Fi network for updates.

**Not known**:

- The role of each number.
- The message layout.
- The encryption after the key swap.

## References

- Our own reading of the vendor app. No public source is known.
