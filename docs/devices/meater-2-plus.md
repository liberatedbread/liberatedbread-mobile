# MEATER 2 Plus / MEATER Pro probe

> **Status**: Spec available, untested
> **Protocol**: BLE GATT
> **Manufacturer**: Apption Labs (active)

## Overview

The newer MEATER probes, with five inner sensors and one for the air. A local client can read them all and the battery without an account.

For the older probes see [MEATER / MEATER+](meater-probe.md).

The machine-readable spec is [`meater-2-plus.yaml`](https://github.com/liberatedbread/liberatedbread-protocol-specs/blob/main/device-specs/devices/meater-2-plus.yaml).

## Initial setup and pairing

| Property | Value |
|---|---|
| Setup required | No |
| Found by | Service `c9e2746c-59f1-4e54-a0dd-e1e54555cf8b`, name `MEATER+` or `meater2`. Scan actively |
| Pairing | None |
| Connections | One. Close the app first |

If the probe refuses to connect after a drop, put it back on its charger for a moment.

**Factory reset**: not known.

## Protocol summary

| Characteristic | Use |
|---|---|
| `7edda774-045e-4bbf-909b-45d1991a2876` | 12 bytes: six signed 16-bit numbers, low byte first, divided by 32, in °C |
| `2adb4877-68d8-4884-bd3c-d83853bf27b8` | 5 bytes: charge in percent (cap at 100), millivolts (2 bytes, low byte first), restart counter, cause of the last restart |

The first number is the tip, the next four go along the probe, and the last is the air
outside the food. The MEATER app corrects the air value before showing it:
`inner5 + 1.2 x (air - inner5)`.

The charger is a separate device. It calls itself `MEATER2` and cannot be connected to.

Read the temperature every 8 seconds. That also keeps the link up.

A value of 6 or 8 bytes means an older probe with a different layout.

## How sure are we?

**Well supported**: the service and both layouts. The vendor app and one
integration that runs on owners' probes agree.

**Not known**: the codes for the last restart.

## References

- [homeassistant-meater](https://github.com/Emkraan/homeassistant-meater)
