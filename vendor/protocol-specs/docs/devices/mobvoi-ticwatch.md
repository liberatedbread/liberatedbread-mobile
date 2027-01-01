# Mobvoi TicWatch Pairing Service

> **Status**: Identify-only (untested)
> **Protocol**: BLE
> **Manufacturer**: Mobvoi
> **Manufacturer Status**: Active

## Overview

A TicWatch can offer a small Bluetooth service of its own. How a message is framed is known, what it says is not.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | `ble_direct` |
| Confidence | medium (not tried by this project) |

Connect and turn on notifications.

## Pairing

The watch wants an encrypted link, so the phone must pair with it first.

## Protocol Summary

| Service | Characteristic | Use |
|---|---|---|
| `735dc4fa-348e-11e7-a919-92ebcb67fe33` | `c5b1d8c4-3496-11e7-b687-92ebcb67fe33` | From the watch |
| `735dc4fa-348e-11e7-a919-92ebcb67fe33` | `c5b1dc5c-3496-11e7-b687-92ebcb67fe33` | To the watch |

Each message starts with `97 91 8d 89` and a 4-byte length, low byte first. Long messages are cut into pieces without a new header.

The service seems to be for iPhones. With Android the watch talks through Wear OS.

## How sure are we?

The UUIDs, the frame and the need to pair are clear in the code. The same library holds the watch's side.

The service is not in the advertisement. The watch sends its name and random manufacturer data of company 0x0046.

Not known yet:

- The message contents.
- Which watches have it.

See `device-specs/devices/mobvoi-ticwatch.yaml` for the full spec.
