# Onkyo, Integra and Pioneer network receivers (eISCP)

> **Status**: Spec available (untested)
> **Protocol**: LAN
> **Manufacturer**: Onkyo
> **Manufacturer Status**: Active

## Overview

Network receivers from Onkyo and Integra, and newer ones from Pioneer. They answer short text commands on TCP port 60128 with no password. The receiver also sends a message when something changes.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes |
| Method | Network setup on the receiver |
| Confidence | medium |

**Factory reset**: With the receiver on, hold CBL/SAT and press ON/STANDBY. The display shows Clear. From the manuals of three models.

## Pairing

No login. Anyone on the network can control the receiver.

## Protocol Summary

Each message is a 16-byte header and a short text. `!1PWR01` with its header is `49 53 43 50 00 00 00 10 00 00 00 08 01 00 00 00 21 31 50 57 52 30 31 0d`.

The full machine-readable spec is `device-specs/devices/onkyo-eiscp-receivers.yaml`.

## How sure are we?

**Well supported** (not run on hardware by us):

- The packet form, discovery and main commands, used by many people.

**Maybes**:

- Input numbers differ a little by model.

**Not known**:

- The volume range of each model, which is not in the answer.

## References

- [onkyo-eiscp](https://github.com/miracle2k/onkyo-eiscp)
- [Home Assistant Onkyo](https://www.home-assistant.io/integrations/onkyo/)
