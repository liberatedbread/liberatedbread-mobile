# Autarco Solar Inverters (Modbus TCP)

> **Status**: Spec Available (untested)
> **Protocol**: WiFi or Ethernet (Modbus TCP)
> **Manufacturer**: Autarco (inverters made by Solis)
> **Manufacturer Status**: Shutdown (bankrupt)

## Overview

Autarco went bankrupt, and Invrida, which took over its monitoring site, charges €30 a
year. The inverters are Solis ones and speak ordinary Modbus TCP at home, with no account.

The facts come from
[autarco-pv-local-control](https://github.com/jorik90/autarco-pv-local-control), tried on
one three-phase S2.LD6000-MIII. An AI agent did that work for the owner, so compare the
values with the inverter's display. This project has not tried them.

Machine-readable spec: `device-specs/devices/autarco-inverter-modbus.yaml`. Where this
page and the spec disagree, the spec wins.

!!! warning "Do not update the network stick"
    Newer Solis firmware often closes port 502, and that ends local reading. Block the
    stick's internet access instead.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes, for a stick that is already on the network |
| Method | `wired` |
| Found by | Router's device list, then TCP port 502 |
| Passphrase protection | unknown |
| Confidence | medium (public source; not replayed) |

Reserve a fixed address for the stick. The inverter does not answer at night.

## Pairing

None. Modbus TCP has no sign-in, so keep the stick on a network you trust. Its web page
starts with the sign-in `admin` / `123456789`; change that.

## Reading

Unit 1, function 04, 20 registers at a time. Addresses count from 0, and 32-bit values
have the high word first.

| Register | Value | Unit |
|----------|-------|------|
| 3004–3005 | Power to the grid | 1 W |
| 3006–3007 | Power from the panels | 1 W |
| 3008–3009 | Energy since installation | 1 kWh |
| 3014 | Energy today | 0.1 kWh |
| 3021–3024 | Voltage and current of both panel inputs | 0.1 V, 0.1 A |
| 3029 | Fault code, 0 for none | |
| 3033–3038 | Grid voltages and currents, L1 to L3 | 0.1 V, 0.1 A |
| 3041 | Temperature, signed | 0.1 °C |
| 3042 | Grid frequency | 0.01 Hz |
| 3043 | 0 waiting, 1 checking, 2 starting, 3 generating | |

The spec has the rest, with example frames.

## Writing

Function 06 on holding registers. These change how much the inverter produces and stay in
force until they are set back.

| Register | Value |
|----------|-------|
| 3006 | `BE` on, `DE` off |
| 3069 | `AA` power limit in use, `55` not in use |
| 3051 | Power limit in 0.01 % |

## References

- [autarco-pv-local-control](https://github.com/jorik90/autarco-pv-local-control)
- [home-assistant-autarco-local](https://github.com/mdcvansanten/home-assistant-autarco-local)
