# Somfy Bluetooth motor (shade / shutter / gate)

> **Status**: Identify-only, untested against hardware
> **Protocol**: BLE (GATT), proprietary vendor characteristics
> **Manufacturer**: Somfy
> **Manufacturer Status**: Active

## Overview

Somfy motors with a Bluetooth module for direct phone control — shades, roller
shutters, awnings, and DIN-rail / gate controllers. The control characteristics
are recovered from the Somfy app, but meaningful writes go through a
PIN-authenticated, encrypted channel that was only partly recovered, so this entry
is **identify-only**: it documents the control surface, not a working drive
sequence. The contract is in
[`somfy-ble-motor.yaml`](https://github.com/liberatedbread/liberatedbread-protocol-specs/blob/main/device-specs/devices/somfy-ble-motor.yaml).

!!! warning "Moving hardware"

    These motors move shutters, awnings and gates; a closing shutter or gate can
    trap or crush. Movement, limit-setting and autoset commands are marked advanced
    in the spec. Never drive hardware without line of sight and the manufacturer's
    interlocks.

## The characteristics

All share the 128-bit base suffix `-cad9-46c6-a2ea-2ca16d57b4a5`; only the leading
32-bit field changes:

| Field | Role |
|---|---|
| `00000004` | position (read/notify) |
| `00000005` | control / go-to-position |
| `00000006` | stop |
| `0000000b` | authenticate (PIN + client id, encrypted) |
| `0000000c` / `0000000d` | open / close |
| `0000000f` | pedestrian (partial) |
| `00000010` | key handshake (ECDH) |
| `00000012` | security level (0 none, 1 auth, 2 auth+enc, 3 enc) |
| `00010005` | direction (01 cw / 00 ccw) |
| `0001000f` | autoset (01 start, 02 stop) |
| `00010001` | reset |

A full config group (`0001xxxx`), a Zigbee group (`0002xxxx`) and a firmware group
(`0004xxxx`) are listed in the spec, plus Nordic-style OTA services.

## How sure are we?

- **Recovered:** the characteristic UUIDs, their roles, the command byte values,
  the security-level enum and the OTA services — read from the app.
- **Not established:** the advertised name/service for scanning; the GATT service
  grouping; the ECDH key handshake and cipher on `…0010`/`…000b`; the position
  encoding. Because the encrypted auth channel isn't reproducible, no working drive
  sequence is given and the entry stays identify-only.

This motor can also be reached through a TaHoma box — see
[somfy-tahoma-developer-mode](somfy-tahoma-developer-mode.md).
