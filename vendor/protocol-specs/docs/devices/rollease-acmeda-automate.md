# Rollease Acmeda Automate (ARC motors)

> **Status**: Spec Available (untested)
> **Protocol**: Bluetooth LE (encrypted frames)
> **Manufacturer**: Rollease Acmeda
> **Manufacturer Status**: Active

## Overview

Automate ARC motors drive window shades. They can be controlled directly over BLE (frames are
encrypted) or through a Pulse / Pulse 2 hub, for which the open `aiopulse` / `aiopulse2` clients
exist.

Machine-readable spec: `device-specs/devices/rollease-acmeda-automate.yaml`. Where this page and
the spec disagree, the spec wins.

!!! warning
    Open/close/position and limit commands move a physical shade. They are marked `advanced` in
    the spec.

## Binding and control

A motor must be bound before it accepts control frames. Binding uses a fixed bootstrap key and an
ECDH P-256 exchange. The motor returns a token and its address, and the client gives it a random
device key to use from then on. The control service is `e73f0101-28a0-4721-a7a2-635fe1108f71`. In the
advertisement, look for the bytes `bb 0f`; position, battery and motor state follow them.

One step of the exchange uses a private key hidden in the vendor app. We do not publish it, so you
cannot bind a motor from this page alone. With the device key of a bound motor you can control it.

A frame is: length (2 bytes), random IV (16 bytes), ciphertext. The cipher is AES-128-CBC with PKCS7
padding. Inside are 6 time bytes, the operation byte, then the body. The AES key is the device key
encrypted with the bootstrap key (AES-ECB). The motor rejects a wrong time.

Operations (the byte at offset 6 after decryption) include read/write attribute, set name,
version, timers, OTA, set clock (`0xf6`), reset (`0xf0`) and heartbeat (`0xfa`). Key write values:

- Operation attribute 2: `0` stop, `1` open, `2` close, `3/4` step up/down, `7/8` set limits.
- Position: attribute 4, value = percent × 100 as a big-endian u16 (`12 04 04 02 hi lo`).
- Angle: degrees = u16 × 180 / 10000.

## Buttons on the motor

From the manual of the 1.1 Nm Li-ion ARC motor. Times are approximate.

- **Pairing mode**: hold P1 for 2 seconds, until the shade jogs once. Release; it beeps once.
- **Factory reset**: keep holding P1 through jogs at 2, 6, 10 and 14 seconds. Release; it beeps four
  times. Limits and pairings are lost.

The manual is written for a radio remote. That pairing mode also allows Bluetooth binding is a guess.

## How sure are we?

**Reported (read from the app, with the open hub clients)**: the service/characteristic UUIDs,
the operation and attribute codes, the frame cipher, the bind steps and the position/angle scaling.

**Fuzzy / maybe**:

- Nothing was tried on a motor.
- Which end is position 0.
- The Pulse Pro network port (guides mention TCP but give none).
