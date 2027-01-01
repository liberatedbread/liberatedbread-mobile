# Solem Bluetooth irrigation

> **Status**: Spec Available (untested)
> **Protocol**: BLE
> **Manufacturer**: Solem
> **Manufacturer Status**: Active

## Overview

Solem makes Bluetooth watering controllers, under its own name and for Toro, Irritrol
and others. A client can read the state, run a valve or a program, and switch the
programs off for some days.

Machine-readable spec: `device-specs/devices/solem-bluetooth-watering.yaml`. Where this
page and the spec disagree, the spec wins.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | `ble_direct` |
| Passphrase protection | not_applicable |
| Confidence | medium |

!!! warning
    These commands open water valves. Stay near for the first run, and send stop
    when done.

1. Connect to a controller that offers one of the listed services.
2. If characteristic 5 is there, do the authentication exchange.
3. Subscribe to characteristic 3. Answers come there.
4. Write the status command to characteristic 2.

## Commands

| Bytes | Does |
|-------|------|
| `3b 00` | Reads the state |
| `31 05 a0 00 00 00 00` | Programs on |
| `31 05 c0 00 DD 00 00` | Programs off for DD days, 0 for no end |
| `31 05 12 VV TT TT TT` | Opens valve VV for TT seconds |
| `31 05 14 00 PP 00 00` | Runs program PP |
| `31 05 15 00 ff 00 00` | Stops |

Write `3b 00` after every other command: the open clients say that it commits the
command. TT is in seconds. An answer starts with the code plus one. Its third byte counts down to 0.

Models with characteristic 5 want an AES exchange first, and then every command and answer
is encrypted too. The spec has the steps.

The BL-NR has its own frames, also in the spec.

## How sure are we?

- **Well supported:** the UUID families, the command codes and the status layout, from the app. Open clients have run a BL-IP with the same frames, with times in seconds.
- **From the app only:** the second valve code `13`, and the authentication exchange.
- **Only the BL-IP is covered for control.** The BL-NR has a few other commands, from one open client. For the others nobody has checked.

## References

- [Solem Home Assistant
  controller](https://github.com/hcraveiro/Home-Assistant-Solem-Bluetooth-Watering-Controller):
  Runs a BL-IP.
-
  [solem-blip-reverse-engineering](https://github.com/pcman75/solem-blip-reverse-engineering):
  First notes on the BL-IP frames.
- [Solem toolkit](https://github.com/hcraveiro/Home-Assistant-Solem-Toolkit): Client for
  the BL-IP and the BL-NR, with the different BL-NR frames.
- [solem-blip-ha](https://github.com/beelzetron/solem-blip-ha): Another BL-IP client.
