# Revolv smart home hub

> **Status**: Identify-only (untested)
> **Protocol**: LAN (serial-over-TCP)
> **Manufacturer**: Revolv (acquired by Nest/Google)
> **Manufacturer Status**: Shutdown

## Overview

A multi-radio smart-home hub. Revolv was acquired and its cloud shut down in 2016; because the app
always routed control through that cloud, the hub no longer works with its app. The local ports
are recorded here for salvage/research.

Machine-readable spec: `device-specs/devices/revolv.yaml`.

## Open ports

From one owner's 2015 scan (firmware 1.4.17). SSH asked for a key; no login was reported on the
serial ports:

| Port | Use |
|------|-----|
| 22 | SSH |
| 12021 | ser2net control |
| 12001 | radio UART, 19200 8N1 |
| 12002 | radio UART, 115200 |
| 12003 | radio UART, 115200 |

Ports 2048, 4901 and 45123 were also open.

## Factory reset

Unplug the hub, hold the small button underneath, plug it in, and let go when the light flashes
yellow and white. Do not do this to keep a hub working: a reset hub wanted Revolv's servers,
which are gone.

## How sure are we?

**Reported**: a single 2015 owner port scan and the FCC grant (ID `2AAITJARVIS1`).

**Fuzzy / maybe**: that 12001 to 12003 are the radios (inferred from their use), which radio sits on which UART, and whether later firmware changed the layout.
