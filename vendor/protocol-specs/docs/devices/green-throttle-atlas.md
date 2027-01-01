# Green Throttle Atlas Controller

> **Status**: Spec Available (untested)
> **Protocol**: Bluetooth Classic RFCOMM/SPP
> **Manufacturer**: Green Throttle Games
> **Manufacturer Status**: Abandoned

## Overview

A 2012-2013 gamepad for Android. **How to read it over serial is not known.** This page records what is known, so that an owner can find out more. The version announced in September 2013 also works as a standard Bluetooth gamepad.

The machine-readable spec is `device-specs/devices/green-throttle-atlas.yaml`.

## Hardware

| Property | Value |
|----------|-------|
| Model | GTA0001 |
| FCC ID | QMOGTA01 |
| Controls | Two sticks, d-pad, four buttons, two triggers, two shoulder buttons, power, start, back |
| Power | 2 x AA |
| Range | 10 ft |

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes |
| Method | `bt_classic_pairing` |
| Passphrase protection | `not_applicable` (no Wi-Fi) |
| Confidence | Low |

1. Fit the batteries and switch it on.
2. Look for a new device in the host's Bluetooth settings. The name and the pairing button are not known.

**Factory reset:** No reset procedure was found.

**Rebinding:** Probably pairs again like other Classic gamepads. This is an assumption; no source says so.

## Pairing

| Property | Value |
|----------|-------|
| Pairing required | unknown |
| Security mode | `unknown` |
| Bonding | unknown |
| Confidence | low |

A PIN, if any, is not known.

## Protocol Summary

The first version sends its data over SPP in an unknown format. No command,
frame or report is known, so the spec has no commands. The later version adds
standard HID.

To learn more, pair a unit, read its SDP record, open SPP and log the bytes
while you move one control at a time.

## How sure are we?

Nothing here was run on our own hardware.

**Well supported**

- Model, controls, batteries and the use of SPP, from the vendor's manual.
- The HID version, from the vendor's press release.

**Maybe**

- The standard SPP service number. The manual only says SPP.

**Not known**

- The Bluetooth name, PIN and pairing button.
- The whole SPP data format.
- The HID report layout of the later version.
- How to tell the two versions apart.
- Where a copy of the Controller Service app can be found.

## References

- [Atlas controller manual (QMOGTA01)](https://fccid.io/QMOGTA01/User-Manual/user-manual-1852568.pdf)
- [Green Throttle announces the HID version](https://pressreleases.triplepointpr.com/2013/09/17/green-throttle-games-announces-hid-compatible-atlas-bluetooth-controller-now-available-for-29-99/)
- [TechCrunch: Green Throttle ends Arena support](https://techcrunch.com/2013/11/08/green-throttle-ends-arena-support-as-the-android-game-microconsole-herd-begins-to-thin/)
- [XDA: Green Throttle controller](https://xdaforums.com/t/green-throttle-controller.3002100/)
