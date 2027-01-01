# Samsung Galaxy Buds

> **Status**: Spec Available (untested)
> **Protocol**: Bluetooth Classic (RFCOMM)
> **Manufacturer**: Samsung Electronics
> **Manufacturer Status**: Active

## Overview

Wireless earbuds from Samsung. Over a serial channel they report battery and wearing state and take
noise control and other settings.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes |
| Method | `bt_classic_pairing` |
| Confidence | medium (not tried by this project) |

Pair once in the phone's Bluetooth settings.

## Pairing

Ordinary Bluetooth pairing.

## Protocol Summary

RFCOMM service `2e73a4ad-332d-41fc-90e2-16bef06523f2`.

`FD`, 16-bit header (payload length plus 3), message ID, payload, CRC, `DD`. Numbers have the low byte
first. The CRC is CRC-16/XMODEM over ID and payload.

| Message | Use |
|---|---|
| `60`, `61` | Status: battery left, right and case, wearing state |
| `78 <mode>` | Noise control: 0 off, 1 noise cancelling, 2 ambient sound, 3 adaptive |
| `7A`, `85`, `8B`, `97` | Voice detect, game mode, sidetone, voice wake-up |
| `A0`, `A1` | Start and stop the find-my-earbuds beep. It is loud |

Noise control off: `FD 04 00 78 00 F0 81 DD`

See `device-specs/devices/samsung-galaxy-buds.yaml` for the full spec.

## How sure are we?

The service, the frame and the start of both status messages are clear in the app for the Buds3 Pro.
Other models may differ.

## References

- [LiveBudsCli](https://github.com/JojiiOfficial/LiveBudsCli)
- [GalaxyBuds-rs](https://github.com/JojiiOfficial/GalaxyBuds-rs)
