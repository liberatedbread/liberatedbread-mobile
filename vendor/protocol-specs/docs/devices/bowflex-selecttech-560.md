# BowFlex SelectTech 560 Smart Dumbbells

> **Status**: Identify-only (untested). Main value formats and commands known from the app; whether the sensor enforces the challenge key is unknown
> **Protocol**: BLE GATT
> **Manufacturer**: BowFlex, formerly Nautilus, Inc. (Chapter 11 in 2024, assets sold to Johnson Health Tech; product and app discontinued)

## Overview

The SelectTech 560 is a pair of adjustable dumbbells, 5–60 lb in 16 steps
selected by turning the handle in its base. Each dumbbell carries a removable
**Sensor Assembly** with two AAA cells, a ► button and a small LCD. The sensor
counts reps inside a motion envelope you calibrate and shows the selected
weight. It works without a phone. The companion app (Android package
`com.veuxlabs.titan.android`, built for Nautilus by Veux Labs) added workout
programmes, set and rest timing, and history. It has been removed from
Google Play.

The machine-readable spec is
[`bowflex-selecttech-560.yaml`](https://github.com/liberatedbread/liberatedbread-protocol-specs/blob/main/device-specs/devices/bowflex-selecttech-560.yaml).

This page records what static analysis of the last app build shows: the
sensor's GATT UUID table, the values the app decodes and the commands it
sends. None of it has been tried on a sensor. On every connection the app
writes a fixed key to a **challenge key** characteristic, and that key may
gate the others. Until a capture settles that, consumers should identify the
sensor and stop.

**No actuation.** The weight selector is purely mechanical. There is no
motor and so no weight-change command to declare, advanced or otherwise.

**Not every "560" has a radio.** The 560 manual BowFlex hosts today
describes a 12-step dumbbell with no sensor or Bluetooth. This page covers
only the 16-step units (with 7.5 / 12.5 / 17.5 / 22.5 lb settings) that have
the Sensor Assembly on the handle.

## Initial Setup and pairing

| Property | Value |
|----------|-------|
| Setup required | No (the sensor works standalone) |
| Method | `ble_direct`, low confidence, never replayed |
| BLE pairing/bond | Unknown |
| App-layer authentication | The app writes a fixed 20-byte key; whether the sensor enforces it is unknown |
| Credentials | None known |

1. Press the ► button on a dumbbell's sensor once to power it. Without a
   synced phone it turns off after about two minutes idle (ten minutes when
   synced).
2. Close any other app that may hold the sensor, scan, and connect. Each
   dumbbell is its own peripheral.
3. Continue only if service `47b4f720-b4b1-11e3-821e-0002a5d5c51b` is
   present after connecting.
4. Stop there. The known writes are untested on hardware.

The vendor manual has the owner power the sensor and open the app, which then
"pairs". There is no button hold, PIN or OS Bluetooth-settings step. The app
writes its challenge key once connected. Whether a link-layer bond also
happens is unknown.

**Scan matching.** The advertised name was never established. Do not use
guesses such as "ST560". The app only accepts a sensor whose first
advertised service UUID is the vendor service, so the spec lists that UUID as
a **reported** scan matcher; nobody has captured it on the air. The app also
uses manufacturer-specific advertisement data as a per-unit identifier, so
scrub it from anything you publish. Never
match on the UUID suffix `0002a5d5c51b`. It is the node field of a version-1
UUID generator and also ends unrelated products' UUIDs (SwitchBot, Parrot
Flower Power).

**Factory reset**: none is documented. Pulling the batteries power-cycles the
sensor, but nobody knows whether it clears anything. The app defines a factory-reset
event code, but no gesture or effect is known.

**Rebinding**: no account or network is stored as far as is known. Close the
old phone's app and connect the new client.

### Sensor controls (from the vendor manual)

| Action | Effect |
|--------|--------|
| ► once | Power on; pause/resume |
| ► twice | Skip to the next period (exercise or rest) |
| ► held 2 s | Mute/unmute (mute icon shown) |
| Hold still at the ready position | Sets the start point (about 10–12 s alone, or at the end of the app's 10 s countdown) |
| Battery icon for ~10 s at power-up | About 10% of battery left; replace both AAA cells |

## Protocol Summary

One vendor service, `47b4f720-b4b1-11e3-821e-0002a5d5c51b`. The names below
describe each UUID's role. Formats are reported from the app; links to
behaviour in the manual are hypotheses. The real characteristic properties
have never been read.

| UUID | Role | Format or use |
|------|------|---------------|
| `4681cb20-b4ad-11e3-af3b-0002a5d5c51b` | App command | uint8 code, see below |
| `a5f644a0-b863-11e3-ac47-0002a5d5c51b` | Battery state | 0 = OK, 1 = low, other = unknown. Not a percentage, not the standard 0x2a19. Width: see below |
| `41447ab0-063a-11e5-a6c0-1697f925ec7b` | Challenge key | Fixed 20-byte ASCII key written by the app; no reply is read; different UUID base |
| `710977a0-b4ab-11e3-8a05-0002a5d5c51b` | Countdown | uint16 little-endian, seconds; 0 clears |
| `84800c20-b4a3-11e3-980b-0002a5d5c51b` | Event | uint8 code, see below |
| `0a63cec0-b4aa-11e3-8f5c-0002a5d5c51b` | Idle timeout | uint16 little-endian, unit unknown; the app sends 20 at workout start |
| `032b9de0-f591-11e3-97fd-0002a5d5c51b` | Play sound | uint16 little-endian, unit unknown; the app sends 500 or 1000 |
| `a80dea40-b4a3-11e3-87e0-0002a5d5c51b` | Position | Raw integer, meaning unknown. Width: see below |
| `96aaed20-b4a3-11e3-b47d-0002a5d5c51b` | Rep count | Current set's reps. Width: see below |
| `bbc70c60-b4a3-11e3-b08f-0002a5d5c51b` | Selected weight | Low nibble of byte 0 is the weight step, see below (read only in effect) |
| `62f864a0-b4ab-11e3-bf54-0002a5d5c51b` | Set-start countdown | Unknown; the app never uses it |
| `8d2f9b40-f8c5-11e3-b162-0002a5d5c51b` | Sleep timeout | Unknown; the app never uses it |
| `e725d040-b4a7-11e3-a0ee-0002a5d5c51b` | Sound state | Mute state; the app never decodes it |

**Width.** Battery, rep count and position are uint8, or uint16
little-endian if the characteristic's Broadcast property bit (0x01) is set.
Which one the sensor uses is unproven.

**Event codes:** 1 single press, 2 double press, 3 envelope definition start,
4 envelope definition done, 5 factory reset, 6 going to sleep, 7 triple
press, 8 idle timeout.

**App command codes:** 1 start set, 2 stop set, 4 count flash on, 5 count
flash off, 6 countdown started, 7 go to sleep, 8 stay awake. The app answers
event 6 with 8 during a workout and with 7 elsewhere.

**Subscribing.** The app reads and subscribes to battery and selected weight,
and only subscribes to rep count, position, event, sound state and idle
timeout. It does not write the client characteristic configuration descriptor
(0x2902) for them. A new client should write it.

**Challenge key.** The app retries a failed key write up to twice. The key is
the same in every copy of the app. Its value is not printed here.

The app also tries to read Device Information
(`0000180a-0000-1000-8000-00805f9b34fb`) strings and the device name from the
sensor, and handles Heart Rate (`0000180d-0000-1000-8000-00805f9b34fb`) for
chest straps. None is established on the sensor, so none is declared.

### What the UUIDs themselves say

All fourteen are RFC 4122 version-1 UUIDs, so each one embeds the time it was
generated. The service and twelve characteristics were generated between
March and June 2014. The challenge-key characteristic was generated on
2015-05-29 with a different node, about fourteen months later. That fits a
characteristic added in a later firmware revision, so early sensors may lack
it. This is an inference, recorded so the next capture can test it.

### Selected-weight decoding

The 16 settings are 5, 7.5, 10, 12.5, 15, 17.5, 20, 22.5, 25, 30, 35, 40, 45,
50, 55 and 60 lb. The low nibble of the selected-weight byte is a zero-based
index into that list: 0 is 5 lb and 15 is 60 lb. If bit 0x10 is set the app
adds 40 lb for an add-on weight kit, which the 560 manual does not mention.
Treat any value with a high-nibble bit set as not a valid 560 weight.

## What a capture needs to answer

- Advertised name and manufacturer data.
- Properties of all thirteen characteristics, which settle the value widths.
- What position means, and when the rep count resets or wraps.
- Set-start countdown, sleep timeout and sound-state formats.
- Whether anything is readable without the challenge key.
  One Android HCI snoop of the vendor app syncing would settle that, together
  with one generic-client session that only subscribes to rep count.
- Whether the app held both dumbbells connected at once.

Scrub the unit's address from anything committed and use a
documentation-range MAC instead.

## Validation

`tests/test_bowflex_selecttech_560_spec.py` checks the UUID table (lowercase,
thirteen characteristics, one off-base) and reproduces the version-1
generation dates with the Python standard library. It also checks that the
16 weight steps agree between pounds and kilograms.

## References

- [SelectTech 560 Assembly / Owner's Manual, Bluetooth edition (PDF)](https://download.bowflex.com/supportdocs/AM_OM/Bowflex/BFX.560.AM.OM.WARR.EN.pdf)
  ([archived copy](https://web.archive.org/web/20231201061115/https://download.bowflex.com/supportdocs/AM_OM/Bowflex/BFX.560.AM.OM.WARR.EN.pdf))
- [SelectTech 560 with 3DT Quick Start guide (PDF, 2019)](https://download.bowflex.com/supportdocs/OM/Bowflex/BFX.560.QuickStart.EN.FRC.ES.pdf)
- [BowFlex SelectTech 560 product page (discontinued)](https://www.bowflex.com/product/560/100581.html)
- [Bloomberg Law: BowFlex sale to Johnson Health Tech approved](https://news.bloomberglaw.com/bankruptcy-law/bowflex-wins-approval-of-37-million-sale-to-johnson-health-tech)
