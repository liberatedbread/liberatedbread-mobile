# Upright GO

> **Status**: Spec Available (untested)
> **Protocol**: BLE
> **Manufacturer**: Upright
> **Manufacturer Status**: Active

## Overview

A small sensor for the upper back that buzzes when you slouch. This page covers
the GO 1 and GO 2. The GO S is named `UprightGOS`. The
vendor's newer app uses the GO 2 services for it. Buzz strength runs backwards: 1 is the strongest, 70 the gentlest.

**Check the model first.** The same action has different numbers:

| Action | GO 1 (`aab1`) | GO 2 (`bac1`) |
|---|---|---|
| Save posture | `01` | `00` |
| Clear posture | `02` | `01` |

Sending the GO 1 number to a GO 2 erases the saved posture.

## Setup and Pairing

Press the button once to turn it on, then connect. The names are `UprightGO` and
`UprightGO2`. On a GO 2 the light is blue when it waits and green when connected.

## Protocol

| | GO 1 | GO 2 |
|---|---|---|
| Battery, % | `aaa1` | `bad1` |
| Charging | `aaa2` | `bad2` |
| Live angle | `aaca` | `bac4` |
| Saved angles | `aab3`, high byte first | `bac2`, low byte first |
| Training or tracking | `aac7` | `bab5` |

These are short for `0000xxxx-0000-1000-8000-00805f9b34fb`.

Sleep and radio-off need the button to wake the device again.

## How sure are we?

Nothing here was tried on a device. It all comes from one version of the vendor
app.

**Well supported:** the services, the names, battery, and the save and clear
numbers. They are plain in the app.

**Maybe:**

- Angles are probably tenths of a degree. They are shown raw.
- What each characteristic allows. It was worked out from how the app uses it.
- Which value turns automatic tracking on for the GO 2.

**Not known:** how stored history is sent.

## References

- [GO 2 user manual](https://uprightpose.com/wp-content/uploads/docs/go-2-multi-web-user-manual.pdf)
- [GO S user manual](https://uprightpose.com/wp-content/uploads/docs/go-s-multi-web-user-manual.pdf)
- [Upright getting started](https://www.uprightpose.com/start/)
- [Spec file](https://github.com/liberatedbread/liberatedbread-protocol-specs/blob/main/device-specs/devices/upright-go.yaml)
