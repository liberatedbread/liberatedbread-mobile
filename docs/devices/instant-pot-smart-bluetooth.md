# Instant Pot Smart Bluetooth (Smart-60)

> **Status**: Spec Available (untested)
> **Protocol**: BLE
> **Manufacturer**: Instant Brands (now Instant Pot Brands)
> **Manufacturer Status**: Abandoned — app reported withdrawn from both stores; vendor through Chapter 11 in June 2023

!!! warning "Remote start heats a sealed pot"
    These commands start pressure-cooking programs. Only start one with someone
    at the cooker, and always offer Cancel. Cancel is the ordinary end-program
    command, untested, and not an emergency stop. The protocol has no
    lid-release or pressure-release command. A delayed start heats hours later,
    when nobody may be near.

## Overview

The Instant Pot Smart (Smart-60, 6 qt) was Instant Pot's first Bluetooth
cooker. Its companion app is reported withdrawn and no longer runs on current phones, but the
cooker still talks BLE straight to a phone with no account: 20-byte frames start
and cancel programs, and the cooker notifies its state, remaining time, pressure
and temperature.

The radio is Bluetooth 4.0 LE (10–15 m per the manual), with no Wi-Fi. The later
Instant Connect / Smart WiFi cookers are a different product.

The one public reverse-engineering is OpenPot, whose README and code disagree in
several places. Two official apps agree with each other and settle those, so the
spec follows them. Nothing has been tried on a cooker.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No network setup; a one-time BLE bond |
| Method | `ble_direct` after bonding |
| Advertised name | `Instant Pot Smart` |
| Confidence | medium (manual + OpenPot) |

**Erase pairings**: hold **Pressure** 10 s (long beep). **Bluetooth off/on**:
hold **Adjust** 10 s. No full factory reset is documented.

## Pairing

| Property | Value |
|----------|-------|
| Pairing required | Yes |
| Security mode | `just_works` (inferred) |
| Bonding | `required` |
| One central at a time | Yes |
| Confidence | medium |

**Entering pairing mode**: while the phone pairs, hold **Adjust** about 3 s
until a short beep, then accept the phone's prompt.

## Protocol Summary

| UUID | Name | Description |
|------|------|-------------|
| `0000dab1-0000-1000-8000-00805f9b34fb` | Command | 20-byte frames starting `aa 55 5a 01` |
| `0000dab2-0000-1000-8000-00805f9b34fb` | Status | Notify; frames start `aa 55 40` |
| `0000daa1-0000-1000-8000-00805f9b34fb` | Clock | uint32 LE seconds since 2001-01-01 local |
| `0000daa2`/`daa3` | Delay timers 1/2 | `[hours, minutes]` |
| `0000daa4-0000-1000-8000-00805f9b34fb` | Clock format | 0 = 24-hour, 1 = 12-hour |
| `0000dac1-0000-1000-8000-00805f9b34fb` | Recipe step | One 20-byte frame per step |
| `0000dac2-0000-1000-8000-00805f9b34fb` | Information | Notify; totals, history, pairing news |

Every command frame's last byte makes all 20 bytes sum to 0 mod 256. Telemetry
is assumed to follow the same rule, but OpenPot never checks it, so check it
and log mismatches rather than dropping frames. Cancel is
`aa555a010e000000000000000000000000000098`; Manual high pressure for 30 minutes
is `aa555a010c20300000001e00000000000000002c`. `tests/test_instant_pot_spec.py`
checks these against the rule.

### Reading the state

In a status frame, byte 4 is the **program** and the high half of byte 5 is the
**state**: 0 off, 1 waiting for a timer, 2 cooking, 3 keeping warm. OpenPot reads
byte 4 as the state, which makes a cooker that is off (`0e`) look like it is
keeping warm. Byte 11 holds the lid and pressure, byte 12 a raw temperature count,
byte 13 the heating level and byte 14 the fault code.

Bytes 9–10 may not be the time left. OpenPot shows them that way, but the later
official app treats them as the program's set time.

### Starting with a delay

Byte 5 is `11` (timer 1) or `12` (timer 2) instead of `20`, and bytes 7–8 are the
delay in hours and minutes. OpenPot writes the delay over the mode byte for
pressure programs; that is a bug in OpenPot, not the format.

See `device-specs/devices/instant-pot-smart-bluetooth.yaml` for the full spec.

## References

- [lizardlab/openpot](https://github.com/lizardlab/openpot)
- [Instant Pot Smart-60 manual (retailer-hosted PDF)](https://images.thdstatic.com/catalog/pdfImages/48/48881aac-b9d8-45f2-8adc-02298ecc7266.pdf)
- [Instant Pot Smart-60 manual (manualslib)](https://www.manualslib.com/manual/2251041/Instant-Pot-Smart-60.html)
