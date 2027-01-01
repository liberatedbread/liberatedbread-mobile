# Sony LED bulb speaker LSPX-102E26

> **Status**: Identify-only (untested)
> **Protocol**: Bluetooth Classic
> **Manufacturer**: Sony
> **Manufacturer Status**: Unsupported

## Overview

This bulb is also a Bluetooth speaker. Any phone or computer can play sound on it.
Control of the light is not known, so use the remote control that comes with it.

Machine-readable spec: `device-specs/devices/sony-lspx-102e26.yaml`. Where this page and
the spec disagree, the spec wins.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes |
| Method | `bt_classic_pairing` |
| Passphrase protection | not_applicable |
| Confidence | medium |

1. Turn the lamp on. Hold the play/pause button on the remote control until the bulb makes a sound.
2. Choose LSPX-102E26 in the Bluetooth settings. If asked for a passkey, enter 0000.

**Factory reset**: hold the white/colour and light-off button on the remote for five seconds until the
light goes out and a sound plays. Let go, then hold it for five seconds again. The bulb blinks red.

## How sure are we?

- **Well supported:** the name and the audio profiles. Sony published them.
- **Not known:** how the app controls the light. It could be Classic or LE.

## References

-
  [Specifications](https://helpguide.sony.net/speaker/lspx-102e26/v1/en/contents/TP0000779773.html):
  Sony help guide for the LSPX-102E26.
- [Startup
  guide](https://www.sony.com/electronics/support/res/manuals/4579/45798941M.pdf): Sony
  startup guide for the LSPX-102E26, with pairing.
