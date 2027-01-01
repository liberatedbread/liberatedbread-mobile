# Sengled Zigbee gateway (E39-G8C)

> **Status**: Identify-only (untested)
> **Protocol**: LAN (EZSP serial-over-TCP, after a community firmware conversion)
> **Manufacturer**: Sengled
> **Manufacturer Status**: Unsupported

## Overview

The Sengled smart hub (model `E39-G8C`). Stock firmware talks only to Sengled's cloud. Community
projects reflash it so its Zigbee radio is reachable as a raw EZSP serial-over-TCP bridge, after
which it works with standard Zigbee stacks (e.g. Home Assistant ZHA via `socket://<hub-ip>:8888`).

Machine-readable spec: `device-specs/devices/sengled-g4.yaml`.

## After conversion

The host CPU bridges the Zigbee radio UART to **TCP port 8888 with no authentication**. Two board
revisions exist (a 16 MiB EFR32MG13 and an 8 MiB EM357); the EM357 uses 57600 baud with software
flow control. A 3.3 V serial console is present at 38400 8N1. Assign the hub a static IP.

## How sure are we?

**Reported (from two community conversion projects)**: the TCP port, the EZSP payload and the
serial settings.

**Fuzzy / maybe**: which radio speed a given image for the 16 MiB board uses. Both use port 8888. The local
interface exists **only after** the conversion, which overwrites the stock radio firmware.
