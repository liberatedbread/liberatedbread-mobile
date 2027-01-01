# Risco alarm panels

> **Status**: Spec Available (untested)
> **Protocol**: LAN (TCP)
> **Manufacturer**: Risco Group
> **Manufacturer Status**: Active

## Overview

Burglar alarm panels from Risco with an IP module. On the home network a client can read zones and
partitions and arm or disarm.

Keep the access code secret and never open the port to the internet. The cipher is weak.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes |
| Method | `wired` |
| Confidence | medium (not tried by this project) |

Needs an IP module and the panel's access code from the installer.

## Pairing

None. The access code is the login. The installer sets it.

## Protocol Summary

Text commands over TCP. The port is set in the panel; `1000` is the usual example.

`02`, two-digit ID, text, `17`, four CRC digits, `03`. The CRC is CRC-16/MODBUS.

| Text | Use |
|---|---|
| `RID`, `LCL`, `RMT=<code>` | Log in |
| `CLOCK` | Keep alive, every 5 seconds |
| `PSTT1?`, `ZSTT*1?` | Partition and zone flags |
| `ARM=1`, `STAY=1`, `DISARM=1` | Arm and disarm |
| `ZBYPAS=1` | Ignore a zone, or stop ignoring it |

Risco cameras answer a broadcast on UDP port 7200 instead.

See `device-specs/devices/risco-panel.yaml` for the full spec.

## How sure are we?

The panel part comes from an open-source client that people use, so we trust it, but this project did
not try it. The camera search was read in the vendor's app and has one source.

## References

- [pyrisco](https://pypi.org/project/pyrisco/)
