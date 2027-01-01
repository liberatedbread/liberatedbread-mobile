# Chatillon DF II force gauge

> **Status**: Spec Available (untested)
> **Protocol**: Serial
> **Manufacturer**: AMETEK Chatillon
> **Manufacturer Status**: Active

## Overview

A handheld gauge that measures push and pull. It answers single-letter commands over a serial cable or USB.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | `wired` |
| Confidence | medium |

1. On the gauge open Communications. Turn Mitutoyo off. Choose RS232 or USB and the speed.
2. Open the serial port at that speed.
3. Send ?.

Choose the speed and the cable type on the gauge.

## Pairing

A cable is all that is needed.

## Protocol Summary

| Send | Use |
|---|---|
| `?` or `X` | The value on the display |
| `S` | The mode: N, TP or CP |
| `U` | Next unit |
| `P` | Next peak mode |
| `F` | Normal or data collection |
| `Y` | Stream values while collecting |
| `Z` | Zero this mode |
| `R` | Zero every mode |

An answer has a sign, digits, a space, the unit (lb, kg, N, oz or g) and CR LF. `ERROR` means
overload. Pull is negative unless the owner changed it.

## How sure are we?

- **From the vendor's manual:** every command.
- **Not in the manual text we have:** data bits, parity and stop bits. 8-N-1 is likely.
- The gauge also has a second command set, named Alternate. It is not covered.

See `device-specs/devices/chatillon-dfii-force-gauge.yaml` for the full spec.
