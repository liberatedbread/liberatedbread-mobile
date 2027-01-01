# Withings Steel HR

> **Status**: Identify-only (untested)
> **Protocol**: Bluetooth Low Energy
> **Manufacturer**: Withings
> **Manufacturer Status**: Active

## Overview

A watch with real hands and a small screen. It measures steps, sleep and heart rate.
[Gadgetbridge](https://gadgetbridge.org/gadgets/wearables/withings/) supports it without an
account, and this page comes from its code. This project has not run it.

The [Body Smart](withings-body-smart-comp-ble.md) scales use the same kind of message but
different services.

Machine-readable spec: `device-specs/devices/withings-steel-hr.yaml`. Where this page and the spec
disagree, the spec wins.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No network to join. Connect as below |
| Method | `ble_direct` |
| Passphrase protection | not_applicable (no network) |
| Confidence | medium (Gadgetbridge and the vendor manual) |

1. Press the side button until the watch is ready to pair.
2. Pair, and enter the code if the watch shows one.
3. Prove the shared secret, then send the first settings.

**Factory reset:** hold the button for 5 to 6 seconds, press three times to reach *Factory
reset*, hold for one second, then press five times. Afterwards remove the watch from the
phone. This erases its data.

## Pairing

| Property | Value |
|----------|-------|
| Pairing required | Yes |
| Bonding | `required` |
| Unpairing | By factory reset |

## Protocol Summary

Everything goes through `00000024-5749-5448-0037-000000000000`. A message is `01`, a type, a
length and structures. Each structure is a type, a length and data. Types and lengths are 16
bits, big-endian.

| Message | Type | Bytes |
|---------|------|-------|
| First message after login | 273 | `01 01 11 00 00` |
| Battery | 1284 | `01 05 04 00 00` |
| Heart rate | 2343 | `01 09 27 00 00` |
| Set time | 1281 | With one 16-byte structure |
| End a sync | 277 | `01 01 15 00 00` |

A history request holds a start time (4 bytes) and the most samples wanted (2 bytes, 0 for all).

Login: each side sends 16 random bytes, and the other answers with SHA-1 of those bytes, the
Bluetooth address as text, and the shared secret.

Phone notifications work the other way round: the phone offers the service and the watch
reads it.

Calibration commands move the hands by motor. Afterwards the hands must be lined up again.

## How sure are we?

**Well supported** (Gadgetbridge uses it on real watches): the service, the message layout,
login, battery, heart rate, time, alarms, goal and history.

**Maybe:**

- The published secret works on a watch that Gadgetbridge set up. A watch tied to a Withings
  account probably has another one.
- Distance and climb probably come in centimetres. The app divides them by 100.
- Two more characteristics are listed on the watch with no known use.

## References

- [Gadgetbridge: Withings](https://gadgetbridge.org/gadgets/wearables/withings/)
- [Vendor setup steps](https://support.withings.com/hc/en-us/articles/227852508-Steel-HR-Steel-HR-Sport-Installing-my-device)
- [Steel HR manual](https://www.manua.ls/withings/steel-hr/manual)
