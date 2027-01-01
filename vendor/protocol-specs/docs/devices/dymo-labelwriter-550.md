# DYMO LabelWriter 550, 550 Turbo and 5XL

> **Status**: Identify-only (untested)
> **Protocol**: LAN (Ethernet) and USB
> **Manufacturer**: DYMO (Newell Brands)
> **Manufacturer Status**: Active

## Overview

Thermal label printers at 300 dots per inch. DYMO published the commands. They go over USB
and, on the 550 Turbo and the 5XL, over Ethernet.

Machine-readable spec: `device-specs/devices/dymo-labelwriter-550.yaml`. Where this page and the spec
disagree, the spec wins.

## Hardware

| Model | Connection | Dots per line |
|-------|------------|---------------|
| LabelWriter 550 | USB | 672 |
| LabelWriter 550 Turbo | USB, Ethernet | 672 |
| LabelWriter 5XL | USB, Ethernet | 1248 |

These printers refuse rolls that do not have a DYMO chip.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | Network cable |
| Confidence | medium |

Plug in the cable. The printer takes an address from the router and announces itself as
`DYMOLW550T…E` or `DYMOLW5XL…E`.

**Factory reset**: there is a command for it. No button is in the manual.

**Rebinding to a new network**: plug it into the other network.

## Pairing

None, and no login.

## Protocol

A job looks like this:

1. `1b 73` and a job number.
2. For each label `1b 6e` and its number, `1b 44` with the size and the picture, then `1b 47`.
   After the last one send `1b 45`.
3. `1b 51` to end the job.

`1b 41 00` asks for the status, and `1b 41 01` also asks for the lock. The answer is 32 bytes with the state, the roll, the labels left and errors.
The spec has all commands and both answer layouts.

## How sure are we?

**Well supported**: the commands are from DYMO's manual.

**Maybe**:

- The manual does not give the network port. It is probably 9100, which DYMO's app uses for an older
  wireless model.
- It does not show how a host asks for the lock that it needs before printing. That byte is from
  DYMO's app.
- It prints two command codes that do not match their letters. The spec notes both.
- We assume that numbers go low byte first.

Other DYMO printers are not covered. The LetraTag 200B and the LabelManager Connect use
Bluetooth, and nobody has written their protocol down.

## References

- [LabelWriter 550 Series Technical Reference (PDF)](https://download.dymo.com/dymo/user-guides/LabelWriter/LW550Series/LW%20550%20Technical%20Reference.pdf)
