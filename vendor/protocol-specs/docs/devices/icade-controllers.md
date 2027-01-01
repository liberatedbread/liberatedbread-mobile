# ION iCade Controllers

> **Status**: Spec Available (untested)
> **Protocol**: Bluetooth Classic HID
> **Manufacturer**: ION Audio
> **Manufacturer Status**: Unsupported

## Overview

The iCade cabinet and its smaller relatives are Bluetooth keyboards. Each button types one letter when pressed and another when let go. Any system that takes a Bluetooth keyboard can use one.

The machine-readable spec is `device-specs/devices/icade-controllers.yaml`.

## Hardware

| Property | Value |
|----------|-------|
| Models | Cabinet, Core, 8-Bitty, Jr, Mobile |
| Name | `ION iCade Game Controller`, `ION iCade CORE Game Controller` |
| Power | 2 x AA (cabinet, Core), 2 x AAA (8-Bitty) |

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes |
| Method | `bt_classic_pairing` |
| Passphrase protection | `not_applicable` (no Wi-Fi) |
| Confidence | Medium |

1. Hold the four bottom-row buttons and the white top-row button for 4 seconds. The coin slot light flashes.
2. Pick the iCade in the host's Bluetooth settings. The host shows a passcode.
3. Enter it on the iCade. Joystick up, down, left, right are 1, 2, 3, 4. The red buttons are 5 (top) and 6 (bottom). The next columns are 7/8 and 9/0.
4. Press a white button for Enter.

**Factory reset:** No reset is described. Starting pairing again is the documented way to change host.

**Rebinding:** It reconnects by itself when a button is pressed. Hold the pairing buttons again for a new host.

## Pairing

| Property | Value |
|----------|-------|
| Pairing required | Yes |
| Security mode | `passkey_entry` |
| Bonding | required |
| Confidence | medium |

Passkey entry applies to the cabinet. The Core probably works the same way, but no digit map for it was found in text.

## Protocol Summary

| Control | Press | Release |
|---------|-------|---------|
| Up | w | e |
| Down | x | z |
| Left | a | q |
| Right | d | c |
| Button 1 | y | t |
| Button 2 | u | f |
| Button 3 | i | m |
| Button 4 | o | g |
| Button 5 | h | r |
| Button 6 | j | n |
| Button 7 | k | p |
| Button 8 | l | v |

Remember which buttons are down in the client, and ignore key repeat. Button
numbers follow the list order in Bluez-IME. They are not printed on the iCade.

## How sure are we?

Nothing here was run on our own hardware.

**Well supported**

- The letters. Several independent sources agree.
- Pairing of the cabinet, from ION's own guide.

**Maybe**

- Pairing and names of the 8-Bitty, Jr and Mobile.
- Which physical button is which number.

**Not known**

- Bluetooth names of the 8-Bitty, Jr and Mobile.
- Pairing steps of the 8-Bitty, Jr and Mobile.
- What report ID 2 carries.
- Which physical button types which letter on each model.

## References

- [iCade quick start guide v1.2](https://archive.org/download/IonIcadeManuals/IcadeQuickstarGuidev1.2.pdf)
- [iCade Core manual](https://www.manua.ls/ion/icade-core/manual)
- [Bluez-IME](https://github.com/kenkendk/android-bluez-ime)
- [Adding iCade support to your game](https://www.kodeco.com/2958-adding-icade-support-to-your-game)
- [CNET: iCade 8-Bitty review](https://www.cnet.com/reviews/icade-8-bitty-retro-wireless-game-controller-ios-android-review/)
