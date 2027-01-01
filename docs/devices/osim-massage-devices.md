# OSIM uJolly 2 and uSqueez 2 massagers

> **Status**: Identify only (untested)
> **Protocol**: WiFi
> **Manufacturer**: OSIM
> **Manufacturer Status**: Active

## Overview

Massage devices with a Wi-Fi module by BroadLink. The app holds a product number and a list of settings for each. We have not worked out how to send a setting on the local network, so this spec only helps to recognise them.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes |
| Method | OSIM app |
| Confidence | low |

The device opens its own Wi-Fi network for setup. The name starts with `OS290S_` (uJolly 2) or `OS393S_` (uSqueez 2). To start it, hold Stop with Lumbar on the uJolly 2 remote, or Stop with Width on the uSqueez 2 panel, for 5 seconds. The blue light then blinks twice at a time.

**Factory reset**: No full reset was found. To clear only the Wi-Fi, hold Stop with Neck & Shoulders (uJolly 2) or with Program (uSqueez 2) for 5 seconds.

## Pairing

The sources do not show whether the device asks for a bond.

## Protocol Summary

The full machine-readable spec is `device-specs/devices/osim-massage-devices.yaml`.

## How sure are we?

**Well supported** (not run on hardware by us):

- The product numbers and setting names.
- The names of the setup networks and the button steps.

**Maybes**:

- The search on UDP port 80.
- The byte order of the product number.

**Not known**:

- The local messages.
- Whether other OSIM chairs use the same module.

## References

- Our own reading of the vendor app. No public source is known.
