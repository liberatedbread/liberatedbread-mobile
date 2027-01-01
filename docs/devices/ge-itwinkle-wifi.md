# GE iTwinkle Wi-Fi lights

> **Status**: Identify-only (untested)
> **Protocol**: Wi-Fi (UDP text)
> **Manufacturer**: GE
> **Manufacturer Status**: Unsupported

## Overview

The Wi-Fi version of GE's iTwinkle lights. The control box makes its own Wi-Fi network. A client joins it and sends short text messages. Nothing is sent back, as far as we know.

The machine-readable spec is `device-specs/devices/ge-itwinkle-wifi.yaml`.

## Hardware

| Property | Value |
|----------|-------|
| Address | One fixed address, in the spec as `ap_ip`. Probably the same on every box |
| Port | UDP 1281 |

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | `none` |
| Passphrase protection | `not_applicable` |
| Confidence | Low |

Join the Wi-Fi network the control box makes, then send. No way to put the lights on a home network is known.

**Factory reset:** No reset was found.

**Rebinding:** The box is its own network, so a new home router changes nothing.

## Pairing

| Property | Value |
|----------|-------|
| Pairing required | No |
| Security mode | `none` |
| Bonding | none |
| Confidence | low |

Anyone on the box's network can control the lights.

## Protocol Summary

Each message is the text `kleCMD`, a command, values, and the four characters `(&'+`, usually with a zero byte after them. The client sends each one three times. The Message column is hex.

| Command | Message | What it does |
|---------|---------|--------------|
| `turn_on` | `6b 6c 65 43 4d 44 32 38 66 66 30 66 30 30 30 30 28 26 27 2b 00` | Lights on, blue at full. The text is kleCMD28ff0f0000(&'+ and one zero byte. |
| `turn_off` | `6b 6c 65 43 4d 44 32 38 30 30 30 30 30 30 30 30 28 26 27 2b 00 00` | Lights off. The text is kleCMD2800000000(&'+ and two zero bytes. |
| `wave` | `6b 6c 65 43 4d 44 32 61 30 30 30 30 30 30 30 30 28 26 27 2b 2e` | Start the wave effect. The text is kleCMD2a00000000(&'+. with no zero byte. |
| `fade` | `6b 6c 65 43 4d 44 32 31 30 30 30 30 30 30 30 30 28 26 27 2b 2e` | Start the fade effect. The text is kleCMD2100000000(&'+. with no zero byte. |

A full color is `kleCMD28ff`, then blue, green and red as two hex digits each, `00` to `0f`, then `(&'+` and a zero byte. Commands for groups of three bulbs are in the spec.

## How sure are we?

Nothing here was run on our own hardware.

**Well supported**

- The messages work for the author of one open client.

**Maybe**

- Everything else. There is no second source.
- That the address is the same on every box.

**Not known**

- The name and password of the box's network.
- Whether the box answers any message.
- The dimmer and the other patterns. They may use the Bluetooth command numbers.

## References

- [node-itwinkle](https://github.com/saw/node-itwinkle)
