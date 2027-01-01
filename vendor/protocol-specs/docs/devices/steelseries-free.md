# SteelSeries Free

> **Status**: Identify-only (untested)
> **Protocol**: Bluetooth Classic HID (gamepad or iCade keyboard)
> **Manufacturer**: SteelSeries
> **Manufacturer Status**: Abandoned

## Overview

A small gamepad from 2012. It needs no app and no account. **Gamepad Mode** is a normal
Bluetooth gamepad for Android, Windows and macOS. **Arcade Mode** types
[iCade](icade-controllers.md) letters, for iOS.

The machine-readable spec is
[`steelseries-free.yaml`](https://github.com/liberatedbread/liberatedbread-protocol-specs/blob/main/device-specs/devices/steelseries-free.yaml).

## Hardware

| Property | Value |
|----------|-------|
| Bluetooth name | `Zeemote: SteelSeries Free` |
| Controls | Two sticks, a d-pad, four numbered buttons, two shoulder buttons |
| USB-style ids in Android | `1038:1412` |
| Power | Battery, charged over USB |

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes |
| Method | `bt_classic_pairing` |
| Passphrase protection | `not_applicable` |
| Confidence | Medium |

1. Hold A for three seconds to turn it on. To change the mode, turn it off and hold A and B for three seconds.
2. Pick `Zeemote: SteelSeries Free` in the Bluetooth settings. The code is `0000` if asked.
3. If iOS shows a number, type it on the controller. The YAML lists which button is which digit.

One blink is Gamepad Mode, two blinks are Arcade Mode. Every second means waiting, every three seconds means connected.

**Factory reset:** The guide has no reset and no way to clear the pairing. Changing the mode is not a reset.

## Pairing

| Property | Value |
|----------|-------|
| Pairing required | Yes |
| Security mode | `legacy_pin` |
| Bonding | `required` |
| Confidence | Medium |

## Protocol Summary

The host's own gamepad or keyboard support does all the work. Android has a key map for
this controller: 304 A, 305 B, 307 X, 308 Y, 310 and 311 the shoulder buttons, 315 Start,
316 Select. These are Linux event numbers, not places in the Bluetooth report.

## How sure are we?

- **Well supported:** the modes, name, code and lights, from the vendor's guide, and the
  Android key map.
- **Fuzzy:** the letters of Arcade Mode. They are probably the usual iCade ones, but the
  guide does not list them. Perhaps there is also a private serial service like the one on
  the [Zeemote JS1](zeemote-js1.md). Nobody has shown that.
- **Not known:** the raw report, and how to clear the pairing.

## References

- [SteelSeries Free user guide](https://downloads.steelseriescdn.com/drivers/userguides/steelseries-free-controller-user-guide_en_win-xp-win-vista-win-7_3264-bit.pdf). SteelSeries Free. Modes, pairing, lights and charging.
- [Android key map for the controller](https://github.com/aosp-mirror/platform_frameworks_base/blob/f9c2ada62f328fac9747983185463e4e67ef4f6b/data/keyboards/Vendor_1038_Product_1412.kl). Button and axis numbers on Android.
