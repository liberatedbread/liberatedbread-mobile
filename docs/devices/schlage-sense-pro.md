# Schlage Sense Pro

> **Status**: Spec Available (untested)
> **Protocol**: Matter over Thread, added over Bluetooth LE
> **Manufacturer**: Schlage (Allegion)
> **Manufacturer Status**: Active

## Overview

A keypad deadbolt, model BE889, with **no keyhole**. Local control is standard Matter over
Thread. It is not a Matter-over-Wi-Fi lock: its Wi-Fi is only for Schlage's cloud.

This spec recognises the lock while it is being added and lists the readings the maker
declared. It does not open the lock. Use a Matter controller for that.

Machine-readable spec: `device-specs/devices/schlage-sense-pro.yaml`. Where this page and the
spec disagree, the spec wins.

!!! warning
    There is no key to fall back on. Keep fresh AA cells in the lock. USB-C on the outside can
    power it for one opening but does not charge it.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes |
| Method | Matter controller and a Thread border router. Or the Schlage Home app |
| Code | Matter QR code or digits. No NFC tag |
| Confidence | medium |

**Factory reset**: the steps were not found.

## Pairing

The Matter setup code. Treat it like a key.

## Protocol Summary

| Item | Value |
|------|-------|
| Maker / product number | `0x1236` / `0x3800` |
| Device type | `0x000A`, door lock |
| Matter version | 1.3 |
| Lock state | Cluster `0x0101`, attribute `0x0000`: 0 not fully locked, 1 locked, 2 unlocked, 3 unlatched |
| Battery left | Cluster `0x002F`, attribute `0x000C`: divide by 2 for percent |
| Battery level | Cluster `0x002F`, attribute `0x000E`: 0 ok, 1 warning, 2 critical |
| Door open or closed | Not reported by this lock |

Do not assume the lock is on endpoint 1. Read the Descriptor cluster.

## How sure are we?

**Well supported**: the numbers, Thread, the attributes and what is missing. They come from the
certificate and the maker's own compliance file.

**Maybe**:

- The Bluetooth advertisement layout follows the Matter standard. It was not seen from a lock.
- The standard Matter lock and unlock commands probably work. Nobody here has tried.
- Schlage's own Bluetooth protocol on this lock is not known.

## References

- [Matter certificate](https://csa-iot.org/csa_product/schlage-sense-pro-4/)
- [Aliro certificate](https://csa-iot.org/csa_product/schlage-sense-pro/)
- [Support page](https://www.schlage.com/en/home/support/faqs/schlage-sense-pro.html)
