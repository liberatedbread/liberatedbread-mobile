# BowFlex SelectTech 560 Smart Dumbbells

> **Status**: Identify-only (untested). GATT table known; formats and challenge handshake unknown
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

This page records what is known: the sensor's GATT UUID table, recovered by
static analysis of the last app build. No characteristic properties, byte
formats or command opcodes were recovered. One characteristic is a
**challenge key**, which may gate the others behind an app-layer exchange.
Until a capture settles that, consumers should identify the sensor and stop.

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
| App-layer authentication | Possibly a challenge-key exchange, format unknown |
| Credentials | None known |

1. Press the ► button on a dumbbell's sensor once to power it. Without a
   synced phone it turns off after about two minutes idle (ten minutes when
   synced).
2. Close any other app that may hold the sensor, scan, and connect. Each
   dumbbell is its own peripheral.
3. Continue only if service `47b4f720-b4b1-11e3-821e-0002a5d5c51b` is
   present after connecting.
4. Stop there. Nothing is known about what to write.

The vendor manual has the owner power the sensor and open the app, which then
"pairs". There is no button hold, PIN or OS Bluetooth-settings step. Whether
that pairing is a link-layer bond, the challenge-key exchange, or just a
connection is unknown.

**Scan matching.** The advertised name was never established. Do not use
guesses such as "ST560". The spec lists the vendor service UUID as a
**hypothetical** scan matcher because nobody has seen it advertised. Never
match on the UUID suffix `0002a5d5c51b`. It is the node field of a version-1
UUID generator and also ends unrelated products' UUIDs (SwitchBot, Parrot
Flower Power).

**Factory reset**: none is documented. Pulling the batteries power-cycles the
sensor, but nobody knows whether it clears anything.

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
describe each UUID's role. Properties were not recorded, and every
behavioural mapping is a hypothesis drawn from the manual.

| UUID | Role | What it probably carries |
|------|------|-------------------------|
| `4681cb20-b4ad-11e3-af3b-0002a5d5c51b` | App command | App-to-sensor commands (starting/ending periods?) |
| `a5f644a0-b863-11e3-ac47-0002a5d5c51b` | Battery level | Vendor battery value, not the standard 0x2a19 |
| `41447ab0-063a-11e5-a6c0-1697f925ec7b` | Challenge key | App-layer challenge; different UUID base |
| `710977a0-b4ab-11e3-8a05-0002a5d5c51b` | Countdown | Start and rest countdowns |
| `84800c20-b4a3-11e3-980b-0002a5d5c51b` | Event | Button actions, calibration events |
| `0a63cec0-b4aa-11e3-8f5c-0002a5d5c51b` | Idle timeout | The 2 min / 10 min power-off |
| `032b9de0-f591-11e3-97fd-0002a5d5c51b` | Play sound | Beep trigger |
| `a80dea40-b4a3-11e3-87e0-0002a5d5c51b` | Position | 3DT motion data |
| `96aaed20-b4a3-11e3-b47d-0002a5d5c51b` | Rep count | Current set's reps |
| `bbc70c60-b4a3-11e3-b08f-0002a5d5c51b` | Selected weight | Handle setting (read only in effect) |
| `62f864a0-b4ab-11e3-bf54-0002a5d5c51b` | Set-start countdown | Countdown before a set |
| `8d2f9b40-f8c5-11e3-b162-0002a5d5c51b` | Sleep timeout | A second timeout; how it differs is unknown |
| `e725d040-b4a7-11e3-a0ee-0002a5d5c51b` | Sound state | Mute state |

The app also handled Device Information
(`0000180a-0000-1000-8000-00805f9b34fb`) and, for chest straps, Heart Rate
(`0000180d-0000-1000-8000-00805f9b34fb`). Neither is established on the
sensor, so neither is declared.

### What the UUIDs themselves say

All fourteen are RFC 4122 version-1 UUIDs, so each one embeds the time it was
generated. The service and twelve characteristics were generated between
March and June 2014. The challenge-key characteristic was generated on
2015-05-29 with a different node, about fourteen months later. That fits a
characteristic added in a later firmware revision, so early sensors may lack
it. This is an inference, recorded so the next capture can test it.

### Selected-weight decoding aid

The 16 settings are 5, 7.5, 10, 12.5, 15, 17.5, 20, 22.5, 25, 30, 35, 40, 45,
50, 55 and 60 lb. A capture can test whether the selected-weight value is a
step index (0–15 or 1–16), pounds, or kilograms.

## What a capture needs to answer

- Advertised name and advertisement contents.
- Properties of all thirteen characteristics.
- Byte formats of rep count, position, event, selected weight, battery and
  the countdowns.
- The challenge-key exchange, and whether anything is readable without it.
  One Android HCI snoop of the vendor app syncing would settle that, together
  with one generic-client session that only subscribes to rep count.
- Whether the app held both dumbbells connected at once.

Scrub the unit's address from anything committed and use a
documentation-range MAC instead.

## Validation

`scripts/test_bowflex_selecttech_560_spec.py` checks the UUID table (lowercase,
thirteen characteristics, one off-base) and reproduces the version-1
generation dates with the Python standard library. It also checks that the
16 weight steps agree between pounds and kilograms, and that the spec declares
no command, parser or entity it cannot back up.

## References

- [SelectTech 560 Assembly / Owner's Manual, Bluetooth edition (PDF)](https://download.bowflex.com/supportdocs/AM_OM/Bowflex/BFX.560.AM.OM.WARR.EN.pdf)
  ([archived copy](https://web.archive.org/web/20231201061115/https://download.bowflex.com/supportdocs/AM_OM/Bowflex/BFX.560.AM.OM.WARR.EN.pdf))
- [SelectTech 560 with 3DT Quick Start guide (PDF, 2019)](https://download.bowflex.com/supportdocs/OM/Bowflex/BFX.560.QuickStart.EN.FRC.ES.pdf)
- [BowFlex SelectTech 560 product page (discontinued)](https://www.bowflex.com/product/560/100581.html)
- [Bloomberg Law: BowFlex sale to Johnson Health Tech approved](https://news.bloomberglaw.com/bankruptcy-law/bowflex-wins-approval-of-37-million-sale-to-johnson-health-tech)
