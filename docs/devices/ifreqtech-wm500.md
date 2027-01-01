# iFreqTech WM500 Wireless Speaker Microphone

> **Status**: Identify-only (untested)
> **Protocol**: Bluetooth Classic
> **Manufacturer**: Quanzhou KST Electronics
> **Manufacturer Status**: Active

## Overview

A clip-on speaker and microphone with a talk button for two-way radios. The other end is an
adapter in the radio's two-pin socket. It also pairs with a phone as a hands-free speaker.

The FCC test report lists the same unit as ABBREE AR-890, BAOFENG BF-890 and Arridioter AD-890.

We know how to recognise and pair it, not how to control it.

Machine-readable spec: `device-specs/devices/ifreqtech-wm500.yaml`. Where this page and the spec
disagree, the spec wins.

## Hardware

| Light | Meaning |
|-------|---------|
| Blinking red and blue | Pairing or disconnected |
| Off | Connected |
| Solid green | Transmitting |
| Solid red, solid blue | Charging, charged |
| Blinking red | Battery low |

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | Switch on and pair |
| Confidence | medium |

Hold the power button for 3 seconds. Then plug the adapter into the radio, or choose the
WM500 in a phone's Bluetooth settings.

**Factory reset**: none is in the manual. Pressing P1 three times clears the pairing with a
phone.

**Rebinding to a new network**: does not apply. It uses no network.

## Pairing

Pairing is required. The WM500 connects to one device at a time, so pairing it with a phone
ends the link to the radio. The manual gives no PIN.

## Protocol

Not known. The FCC test report shows Bluetooth Classic. With a phone, P1 answers and rejects
calls and pauses music, so it probably has the usual hands-free and music profiles.

The talk button makes a radio transmit. Transmit only where you have a licence.

## How sure are we?

**Well supported**: the buttons, lights and pairing steps are from the manual.

**Maybe**:

- The name `WM500` in a Bluetooth scan is a guess.
- So are the profiles. How the talk button is sent to the adapter is not known.
- The FCC filing is by Quanzhou KST Electronics and does not mention iFreqTech. The model
  and the functions match.

## References

- [WM500 user manual](https://fccid.co/api/files/s2/fccids/2AL6T-WM500/files/9ccb6158_User_Manual.pdf)
- [FCC 2AL6T-WM500](https://fccid.co/fcc/2AL6T-WM500)
