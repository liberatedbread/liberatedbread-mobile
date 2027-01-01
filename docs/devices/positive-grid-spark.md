# Positive Grid Spark guitar amps

> **Status**: Spec available (untested)
> **Protocol**: BLE
> **Manufacturer**: Positive Grid
> **Manufacturer Status**: Active

## Overview

Practice amps with sound effects. An app picks presets and changes effects over Bluetooth, with no login. Messages are like MIDI system messages inside a small block.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | Connect directly |
| Confidence | low |

**Factory reset** (from the manuals; it puts the factory presets back and forgets the Bluetooth pairing):

- **Spark 40:** Turn it off. Hold TAP while you turn it on, and let go when TAP blinks. Hold TAP again until all four channel lights blink, then let go at once.
- **Spark 2:** Turn it off. Hold the power button and the preset knob until the power light turns white. Then hold the power button until all four preset lights blink. The amp turns itself off.

## Pairing

The sources do not show whether the device asks for a bond.

## Protocol Summary

| UUID | Name | Properties |
|------|------|-----------|
| `0000ffc0-0000-1000-8000-00805f9b34fb` | **Amp control** | |
| `0000ffc1-0000-1000-8000-00805f9b34fb` | To the amp | write, write_without_response |
| `0000ffc2-0000-1000-8000-00805f9b34fb` | From the amp | notify |

### Commands

| Command | Bytes (hex) | Meaning |
|---------|-------------|---------|
| `preset_1` | `01 fe 00 00 53 fe 1a 00 00 00 00 00 00 00 00 00 f0 01 01 00 01 38 00 00 00 f7` | Pick preset 1. |
| `preset_2` | `01 fe 00 00 53 fe 1a 00 00 00 00 00 00 00 00 00 f0 01 01 01 01 38 00 00 01 f7` | Pick preset 2. |
| `preset_3` | `01 fe 00 00 53 fe 1a 00 00 00 00 00 00 00 00 00 f0 01 01 02 01 38 00 00 02 f7` | Pick preset 3. |
| `preset_4` | `01 fe 00 00 53 fe 1a 00 00 00 00 00 00 00 00 00 f0 01 01 03 01 38 00 00 03 f7` | Pick preset 4. |
| `get_current_preset` | `01 fe 00 00 53 fe 17 00 00 00 00 00 00 00 00 00 f0 01 01 00 02 10 f7` | Ask which preset is in use. |
| `get_name` | `01 fe 00 00 53 fe 17 00 00 00 00 00 00 00 00 00 f0 01 01 00 02 11 f7` | Ask for the amp name. |
| `get_firmware` | `01 fe 00 00 53 fe 17 00 00 00 00 00 00 00 00 00 f0 01 01 00 02 2f f7` | Ask for the firmware version. |

The full machine-readable spec is `device-specs/devices/positive-grid-spark.yaml`.

## How sure are we?

**Well supported** (not run on hardware by us):

- The message form and the listed commands on the Spark 40.

**Maybes**:

- That newer amps use the same form and block header.

**Not known**:

- The full list of effects and knobs on newer amps.
- The role of ffc8, ffc9 and ffca.
- Wi-Fi control of newer amps.

## References

- [Spark protocol project](https://github.com/paulhamsh/Spark)
- [FCC Spark 2](https://fccid.co/fcc/2A348SPARK2)
- [FCC Spark LIVE](https://fccid.co/fcc/2A348SPARKLIVE)
