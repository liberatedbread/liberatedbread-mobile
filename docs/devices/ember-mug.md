# Ember Mug

> **Status**: Core BLE protocol hardware-verified on Mug 2; other body styles are community-reported
> **Protocol**: BLE
> **Manufacturer**: Ember Technologies
> **Manufacturer Status**: Active

## Overview

Temperature-controlled drinkware family including Ember Mug 2 (10/14 oz), Travel Mug 2/2+, Cup (6 oz), and Tumbler (16 oz). Temperature control, LED colour and telemetry all work over local BLE without the cloud. A phone or computer pairs with the mug once, and a new or factory-reset mug also has to be claimed once before it accepts commands.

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
| `0x0014` | LED Color | R/W | R, G, B, then a byte labelled brightness/alpha; the fourth byte is the app's brightness setting |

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

## Pairing and claiming

| Property | Value |
|----------|-------|
| Pairing required | Yes, once for each phone or computer |
| Method | Just Works (no PIN) |
| Claim required | Once, for a new or factory-reset mug |

These are two different things, and a mug usually needs both.

**Pairing lets a device connect again.** An unpaired phone or computer can connect while the
mug is in pairing mode, but not afterwards. To pair:

1. Close the Ember app. The mug takes one connection at a time.
2. Hold the base button until the light blinks blue, then let go at once.
3. Connect and pair. On Linux a pairing agent must be running. On Apple devices, reading
   the DSK (`fc54000e`) makes the system ask.

**Claiming lets the mug accept commands.** An unclaimed mug can be read, but refuses writes
with ATT error `0x03`, paired or not. It is unclaimed if `fc54000f` reads as twenty zero
bytes. To claim it, write 20 bytes computed from its Bluetooth address `a0`…`a5`:

```python
mixed = bytes([a0, a0 ^ a1, a1 ^ a2, a2 ^ a3, a3 ^ a4, a4 ^ a5, a5])
udsk = hashlib.sha256(mixed).digest()[19:] + mixed
```

Then read `fc54000f` back and compare. The claim lasts until a factory reset.

The formula gives exactly the value the official app wrote to our Mug 2. Using it to claim a
mug is reported to work on a new Mug 3, but has not been tried on a reset Mug 2. If the mug
refuses it, set it up once in the Ember app, which needs no account. We have not tested
whether the app can claim a mug with its internet access blocked.

A random value does not work. python-ember-mug 1.4.0b2 tries one, and what it sends is also
too long: 14 random bytes become 28 hex characters, then 40 bytes of Base64. The mug takes 20.

## Factory reset and rebinding

**On a Mug 3, Ember says 7 seconds is enough:** the light blinks blue at 5 seconds (pairing) and
yellow at 7 (reset).

On a Mug 2, hold the base button for about 15 seconds. The LED goes blue, then yellow, then red; release as soon as it turns red. This was verified on both firmware 367 and 394.

Reset clears the UDSK claim, date/time, target temperature, and LED setting while preserving device identity, firmware, hardware version, and DSK. The mug then has to be claimed again before it accepts commands. For ordinary connection trouble, first close other clients or power-cycle the mug: only one BLE connection is allowed, and a reset is usually unnecessary.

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
- Tom (moritonal) -- the claim formula
- Devin Wittmayer -- hardware verification against Mug 2 firmware 367 (2026-08), including the target-temperature vector, raw liquid-level behavior, and first-time claim findings
