# Meshtastic Radios

> **Status**: Spec Available (untested)
> **Protocol**: BLE (also USB serial and TCP)
> **Manufacturer**: Various (Meshtastic firmware)
> **Manufacturer Status**: Active

## Overview

LoRa radios from many makers that run the Meshtastic firmware. They pass text messages
and positions between them without a phone network.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | `ble_direct` |
| Confidence | medium (from the firmware source, not tried) |

Switch the radio on, connect and enter the PIN. A new radio also needs its region set in
the Meshtastic app before it transmits.

**Factory reset:** in the Meshtastic app's administration settings. It erases channels and
keys and cannot be undone. Button resets depend on the board.

## Pairing

Six-digit PIN, shown on the radio's screen. Radios without a screen use `123456`. If pairing
fails, remove the radio from the phone's Bluetooth settings and try again.

## Protocol Summary

Service `6ba1b218-15a8-461f-9fa8-5dcae273eafd`. Messages are protocol buffers.

| Characteristic | Use |
|---|---|
| `f75c76d2-129e-4dad-a1dd-7866124401e7` | Write one message to the radio |
| `2c55e69e-4993-11ed-b878-0242ac120002` | Read the next message. Empty means no more |
| `ed9da18c-a800-4f66-a670-aa7547e34453` | Notifies when there is something to read |

Write `18 01` to ask for the radio's identity, settings and known nodes, then read until
empty. Over USB serial (115200 baud) and TCP port 4403 each message has `94 c3` and a
two-byte length, high byte first, in front.

See `device-specs/devices/meshtastic-radio.yaml` for the full spec.
