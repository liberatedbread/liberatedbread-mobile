# SOOIL Dana Insulin Pumps

> **Status**: Identify-only (untested)
> **Protocol**: BLE
> **Manufacturer**: SOOIL Development
> **Manufacturer Status**: Active

## Overview

DANA RS, DANA-i and DANA-i2 insulin pumps.

**This pump delivers insulin, and a wrong message can kill.** This page only helps a program
recognise the pump and leave it alone. Command codes, keys, pairing secrets and key derivation
were left out on purpose. To use the pump with a phone, use the maker's app or follow the
[AndroidAPS documentation](https://androidaps.readthedocs.io/en/latest/CompatiblePumps/DanaRS-Insulin-Pump.html)
with your diabetes team. Nothing here is for diagnosis or dosing.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes, in the maker's app or AndroidAPS |
| Method | `device_ui` |
| Confidence | low (from AndroidAPS source, not tried) |

This project offers no way to connect. A scanner should not connect either: it could take the link away from the app looking after someone.

## Pairing

The user approves it on the pump's own screen. Depending on the model, the pump also shows codes to type into the app or a six-digit number for the phone.

## Protocol Summary

The name is the pump's serial number: three letters, five digits and two letters. Do not log it.

From outside, a message is `a5 a5`, a length, scrambled contents, a CRC and `5a 5a`. Pumps with
newer encryption use `aa aa` and `ee ee`. A whole message is the length + 7 bytes.

See `device-specs/devices/sooil-dana-insulin-pumps.yaml` for the full spec.
