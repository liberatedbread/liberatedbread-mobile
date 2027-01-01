# Hotone Ampero Control

> **Status**: Spec Available (untested)
> **Protocol**: BLE, BLE MIDI
> **Manufacturer**: Hotone

## Overview

A Bluetooth MIDI foot controller. It sends standard MIDI. A second service reads
the names and contents of its 100 banks.

## Initial Setup

Turn it on, connect and subscribe to `36d70002`. Write `00 0a` to `36d70001`.

**Factory reset**: not recorded.

## Protocol Summary

The settings service is `4fc669c6-16cc-4bef-9629-0146097fc45c`. `00 0a` lists the
bank names. To read a bank write three things: bank and `06`, then bank and `01 00 d5 01`, then
bank and `08 01`. The data comes on `36d70002` in parts of 20 bytes, and a shorter part ends it.
It holds the display text and, for each switch, a label and a MIDI message.

## How sure are we?

- **From one open project**: everything here. The vendor app has the same service numbers. It was written with an AI from a
  recording, and nobody has confirmed it.
- **Maybe**: the switch command and the scan by service.
- **Unknown**: the 9-byte switch settings and the Bluetooth name.

## References

- [Ampero Control web app](https://github.com/lbrutti/claude-ampero-control-web-app)
- [Ampero Control manual](https://res.hotoneaudio.com/prod/support/Ampero%20Control_Manual_EN_V02_210526.1629081618701.pdf)

See `device-specs/devices/hotone-ampero-control.yaml` for the full spec.
