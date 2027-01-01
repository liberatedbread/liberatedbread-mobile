# Qolsys IQ Panel alarm panels

> **Status**: Spec available (untested)
> **Protocol**: LAN (TLS)
> **Manufacturer**: Qolsys
> **Manufacturer Status**: Active

## Overview

Alarm panels with two local links. The older one is a simple text link made for Control4. It works on IQ Panel 2 and 2+ from software 2.5.3 and on IQ Panel 4 from 4.1. The newer one acts as an extra wall screen and uses MQTT with certificates.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes |
| Method | Turn on the Control4 link, Pair as an extra wall screen |
| Confidence | medium |

**Factory reset**: Not found in our sources.

## Pairing

The Control4 link asks for a token in every message. Arming and disarming also need a user code.

## Protocol Summary

The full machine-readable spec is `device-specs/devices/qolsys-iq-panel.yaml`.

## How sure are we?

**Well supported** (not run on hardware by us):

- The Control4 messages, from a client in daily use.
- The steps of the IQ Remote pairing.

**Maybes**:

- That the newest software keeps the Control4 link.

**Not known**:

- The full list of MQTT commands.
- Whether the panel limits the number of Control4 clients.

## References

- [qolsysgw](https://github.com/XaF/qolsysgw)
- [QolsysController](https://github.com/EHylands/QolsysController)
