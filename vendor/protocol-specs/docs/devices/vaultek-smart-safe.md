# Vaultek Bluetooth safes

> **Status**: Identify-only (untested)
> **Protocol**: BLE
> **Manufacturer**: Vaultek Safe
> **Manufacturer Status**: Active

## Overview

Small safes with Bluetooth LE. This page only helps to recognise one; the messages are encrypted.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | `ble_direct` |
| Confidence | low (not tried here) |

Use the vendor's app, close to the open safe.

## Pairing

The newer app makes up a secret key for each safe and keeps it. To pair a phone, hold
`3` and the PROGRAM button inside the safe together until the keypad flashes green. On a DS model
hold `1` and the left PROGRAM button. This is from the app's own text.

Older safes use the user's password: the app encrypts its messages with it.

## Protocol Summary

Newer safes use service `00000000-f08f-5765-9ebc-c429ce264e7b`, older ones
`0e2d8b6d-8b5e-91d5-b370-6f0a1bc57ab3` with characteristic `ffe1`. Both encrypt what they send.

## How sure are we?

- **Good:** The services, and the advertised names: `VS_` on newer safes, `VT_` or `VAULTEK` on older ones.
- **Good:** How the newer messages are wrapped (libsodium). The spec has the steps.
- **Maybe:** The services are probably in the advertisement, but the app looks at the name.
- **Left out on purpose:** The newer app's commands can be read: open the safe, status, settings, log,
  fingerprints and keep-alive. We do not list them, because it is not known whether the safe itself
  refuses a phone that was never paired. The project's maintainer will decide.
- **Not known:** The cipher and commands of the older safes.
- **Not known:** The Wi-Fi models.

See `device-specs/devices/vaultek-smart-safe.yaml` for the full spec.
