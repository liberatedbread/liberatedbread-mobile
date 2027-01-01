# Polaroid Hi-Print 2x3 pocket printer (generation 2)

> **Status**: Spec available (untested)
> **Protocol**: Bluetooth Classic
> **Manufacturer**: Polaroid
> **Manufacturer Status**: Active

## Overview

A pocket photo printer that prints on sticky cards with a dye cartridge. It takes a normal JPEG over a Bluetooth serial link. The first generation uses a different Bluetooth LE protocol and is not covered.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes |
| Method | Pair in the system settings |
| Confidence | medium |

**Factory reset**: Not found in our sources.

## Pairing

Pair through the operating system first.

## Protocol Summary

The printer leads the transfer: it asks for parts of the JPEG and the client answers with exactly those bytes.

The full machine-readable spec is `device-specs/devices/polaroid-hi-print-gen2.yaml`.

## How sure are we?

**Well supported** (not run on hardware by us):

- The whole print flow for firmware 2.76. The header and command numbers also match the vendor app.

**Maybes**:

- Other sizes and brands.
- Cancel.

**Not known**:

- The battery unit.
- Recovery after an error.
- The first generation protocol.

## References

- [hiprint-protocol-dotnet](https://github.com/jorgeavaldez/hiprint-protocol-dotnet)
