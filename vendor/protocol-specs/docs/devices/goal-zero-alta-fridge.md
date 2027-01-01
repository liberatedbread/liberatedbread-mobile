# Goal Zero Alta Portable Fridge

> **Status**: Spec available, untested against hardware
> **Protocol**: Bluetooth Low Energy, short binary frames
> **Manufacturer**: Goal Zero
> **Manufacturer Status**: Active

## Overview

The Alta 50 and Alta 80 are portable compressor fridges. They have Bluetooth and
no Wi-Fi.

The machine-readable contract is
[`goal-zero-alta-fridge.yaml`](https://github.com/liberatedbread/liberatedbread-protocol-specs/blob/main/device-specs/devices/goal-zero-alta-fridge.yaml).

**Does mine fit?** The Bluetooth name starts with `gzf1-50` or `gzf1-80`.

## Frames

`FE FE`, length, command, data, then the sum of all earlier bytes as two bytes, high
byte first. The length counts everything after itself.

| Action | Bytes |
|---|---|
| Read settings | `FE FE 03 01 02 00` |
| Left box to 4 | `FE FE 04 05 04 02 09` |
| Right box to -18 | `FE FE 04 06 EE 02 F4` |

Write to characteristic `1235` of service `1234`. Replies come as notifications on
`1236`, with both temperatures, the power state, the cooling mode and the battery
level. Temperatures are in the unit the fridge is set to.

To turn the fridge on or off, or to change the mode, the app writes all settings at
once. That command is marked advanced. Read first, change one value, and note that
the order is not the same as in the reply.

## Initial setup

None needed for Bluetooth.

**Factory reset**: a Bluetooth command exists. What it changes is not recorded.

## Pairing

The app sends a bind command when it adds a fridge. Whether someone must press a
button on the fridge is not known.

## How sure are we?

**Well supported.** The commands, the byte positions and the checksum, in the sense
that we read them in the maker's app. Nobody has tried them here, and there is no
second source.

**Maybes.**

- What bind does, and whether it is needed.
- Whether an Alta 50 sends a shorter reply.
- The command that sets a single temperature with no left or right.
- The battery voltage decimals.

## References

- [Alta 50 product page](https://goalzero.com/products/alta-50-portable-refrigerator-freezer-electric-cooler)
- [User guides](https://goalzero.com/pages/user-guides)
