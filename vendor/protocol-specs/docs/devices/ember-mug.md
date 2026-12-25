# Ember Mug

> **Status**: Core BLE protocol hardware-verified on Mug 2; other body styles are community-reported
> **Protocol**: BLE
> **Manufacturer**: Ember Technologies
> **Manufacturer Status**: Active

## Overview

Temperature-controlled drinkware family including Ember Mug 2 (10/14 oz), Travel Mug 2/2+, Cup (6 oz), and Tumbler (16 oz). Claimed mugs support local BLE temperature control, LED colour, and telemetry without cloud access. A new or factory-reset mug must first be claimed through the official Ember app; an independent client cannot yet reproduce its UDSK derivation.

## Hardware

| Property | Value |
|----------|-------|
| Models | Mug 2 (CM19/CM21M), Travel Mug 2 (TM19), Cup (CM21S), Tumbler (CM21XL) |
| Chipset | Unknown (BLE SIG company ID is firmware-dependent: 0xFFFF on a fw-367 Mug 2, 0x03C1/961 on a fw-394 Mug 2) |
| Radio | BLE |
| Tested versions | Mug 2, hardware version 10, firmware 367 and 394 |
| App evidence | Android 4.5.9 (versionCode 220), verified from the local package; the later store listing reviewed was 4.5.10 |
| FCC ID | Not documented |

## Protocol Summary

### BLE Services

All characteristics use UUID pattern `fc54XXXX-236c-4c94-8fa9-944a3e5353fa`.

| UUID (short) | Name | Properties | Description |
|-------------|------|------------|-------------|
| `0x3622` | Mug Service | - | Primary service (Mug/Cup/Tumbler) |
| `0x3621` | Travel Mug Service | - | Primary service (Travel Mug) |
| `0x0001` | Mug Name | R/W | UTF-8; 20-byte names were accepted on Mug 2, so 14 is not a device limit |
| `0x0002` | Current Temperature | R | uint16 LE, value * 0.01 = degrees C |
| `0x0003` | Target Temperature | R/W | uint16 LE, value * 0.01 = degrees C; 0x0000 = temperature control off |
| `0x0004` | Temperature Unit | R/W | 0x00 = Celsius, 0x01 = Fahrenheit; display preference only |
| `0x0005` | Liquid Level | R | Raw byte; neither a stable fill percentage nor a reliable empty detector |
| `0x0006` | Date Time Zone | R/W | 4-byte Unix timestamp LE + 1-byte TZ offset |
| `0x0007` | Battery | R | byte 0: percent (5-100), byte 1: on charger (0/1) |
| `0x0008` | Liquid State | R | 0=standby, 1=empty, 2=filling, 3=cold/no control, 4=cooling, 5=heating, 6=target, 7=warm/no control |
| `0x000C` | Firmware | R | 4-6 bytes: firmware and hardware uint16 LE, plus optional bootloader uint16 LE |
| `0x0012` | Push Event | N | Event ID (1-9) prompts a delayed re-read of the related characteristic |
| `0x0014` | LED Color | R/W | R, G, B, then a byte labelled brightness/alpha; the fourth byte's visible effect is unverified |

To set a nonzero target, encode `round(target_celsius * 100)` as one little-endian uint16. For example, 56.50 °C becomes raw 5650 and wire bytes `12 16`. Normal client bounds are 49-63 °C (raw 4900-6300); writing `00 00` is the separate temperature-control-off operation. State 1 and liquid level 0 can persist with a full mug, so neither proves that the mug is empty.

### Push Events

| ID | Event | Action |
|----|-------|--------|
| 1 | Battery Changed | Re-read battery |
| 2 | Charger Connected | Re-read charging state |
| 3 | Charger Disconnected | Re-read charging state |
| 4 | Target Temp Changed | Re-read target temp |
| 5 | Drink Temp Changed | Re-read current temp |
| 6 | Auth Info Not Found | Check the claim state |
| 7 | Liquid Level Changed | Re-read the raw liquid level |
| 8 | Liquid State Changed | Re-read liquid state |
| 9 | Battery Voltage State Changed | Re-read battery |

The characteristic can lag its own event. On Mug 2, a read one second after a charger event still returned the old value; wait about two seconds or poll until the value changes.

### Discovery

- Advertised name starts with `"Ember"` (e.g., "Ember Ceramic Mug").
- BLE SIG company ID is firmware-dependent, measured in both idle and pairing states on each unit: `0xFFFF` on a fw-367 Mug 2, `0x03C1` (961) on a fw-394 Mug 2. Filter on the name and treat the company ID as corroboration.
- The Ember service UUIDs are absent from ordinary advertisements. An active scanner sees `fc543622-236c-4c94-8fa9-944a3e5353fa` only while the base button is held.
- Ordinary state reads work without pairing. Reading the DSK requires an encrypted link and a working BLE pairing agent.

## Initial claim and local control

An already-claimed mug can be controlled directly over BLE. For a new mug, or after a factory reset, hold the base button until the pairing LED appears and complete the initial claim in the official Ember app, then close the app so it releases the single BLE connection.

An unclaimed Mug 2 rejects every write, including UDSK, with ATT error `0x03`; writing a random UDSK cannot initialize it. Two official-app installs produced the same device-derived UDSK, including a fresh guest install with no Ember account on firmware 394. The derivation is unknown, and a network-blocked claim has not been tested.

## Factory reset and rebinding

Hold the base button for about 15 seconds. The LED goes blue, then yellow, then red; release as soon as it turns red. This was verified on both firmware 367 and 394.

Reset clears the UDSK claim, date/time, target temperature, and LED setting while preserving device identity, firmware, hardware version, and DSK. Complete the official-app claim again before using third-party writes. For ordinary connection trouble, first close other clients or power-cycle the mug: only one BLE connection is allowed, and a reset is usually unnecessary.

## Tools Used

- [x] App package inspection
- [x] Community open-source implementations
- [x] Hardware reads, writes, notifications, and factory resets on two Mug 2 units

## References

- [orlopau/ember-mug](https://github.com/orlopau/ember-mug) -- protocol documentation
- [sopelj/python-ember-mug](https://github.com/sopelj/python-ember-mug) -- Python library
- [sopelj/hass-ember-mug-component](https://github.com/sopelj/hass-ember-mug-component) -- Home Assistant integration

## Contributors

- @orlopau -- original reverse engineering
- @sopelj -- Python library and HA integration
- Devin Wittmayer -- hardware verification against Mug 2 firmware 367 (2026-08), including the target-temperature vector, raw liquid-level behavior, and first-time claim findings
