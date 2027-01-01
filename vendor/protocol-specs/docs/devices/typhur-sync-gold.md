# Typhur Sync Gold Meat Thermometer

> **Status**: Identify-only (untested)
> **Protocol**: 915 MHz from probe to base; BLE and Wi-Fi from base to app
> **Manufacturer**: Typhur
> **Manufacturer Status**: Active

## Overview

Sync Gold Dual (WT05) and Quad (WT04). The probes can be read with a software radio. Nobody has used the Bluetooth link of the base without the app yet.

## Reading the probes by radio

`rtl_433` has it as protocol 377. Each frame has 24 bytes after the sync word `57 54`:

| Bytes | Meaning |
|---|---|
| 0 to 2 | probe id |
| 4 | bit `08`: in the base |
| 5 | `57` for Typhur |
| 6 to 15 | five inside temperatures, 0.01 °C, low byte first |
| 16 to 17 | air temperature, 0.1 °C |
| 18 to 19 | battery, 0.01 V |
| 20 to 21 | counter |
| 22 to 23 | CRC-16, polynomial 8005, high byte first |

If byte 5 is `1D`, it is a ThermoMaven probe with another scale. Do not decode it this way.

## Bluetooth

The base offers service `ffff` with `ff01` to write and `ff02` to listen. Messages are JSON, compressed with Zstandard, in an envelope like Espressif's BluFi. The app encrypts only during setup. It first sends its account number and waits to be trusted. Whether the base trusts any other account is not known, so **control over Bluetooth is not proven**. The spec has the format.

## Pairing

| Question | Answer |
|---|---|
| Is pairing required? | Unknown |

## Reset

Hold `<` and `>` together for 5 seconds, then follow the screen.

## How sure are we?

**Well supported**: the radio frame. An open decoder read 23 public recordings with a correct checksum.

**Maybe**: everything about Bluetooth. It was read from the vendor app, and nobody has recorded the link.

Nothing here was run on hardware by this project.

## References

- <https://github.com/merbanan/rtl_433/issues/3138>
- <https://github.com/merbanan/rtl_433/issues/3627>
- <https://www.typhur.com/help-guide/typhur-sync-gold-series>
