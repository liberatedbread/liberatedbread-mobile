# Huawei SUN2000 Inverter and LUNA2000 Battery

> **Status**: Spec Available (untested)
> **Protocol**: Modbus TCP, port 502 (also 6607)
> **Manufacturer**: Huawei
> **Manufacturer Status**: Active

## Overview

SUN2000 inverters answer Modbus TCP through the Smart Dongle, an EMMA, or their own hotspot. That gives solar, grid meter and battery readings without a FusionSolar account.

## Setup

Modbus TCP is off as shipped. In the vendor app, signed in as installer: Settings, Communication configuration, Dongle parameter settings, Modbus-TCP. Choose *restricted* and give the client's address. The dongle serves one client at a time.

The inverter's hotspot is `SUN2000-` and the serial number, first password `Changeme`. The installer password starts as `00000a`.

## Reading it

Connect, wait a second, then read with function 0x03. Unit 1 is the usual inverter behind a dongle; 0, 2 and 100 also occur. Numbers are big-endian, high word first, and register numbers are used as printed.

| Block | Registers | Holds |
|---|---|---|
| `read_inverter` | 32064 to 32090 | solar input, output, temperature, status |
| `read_energy` | 32106 to 32115 | energy today and in total |
| `read_meter` | 37100 to 37137 | grid power and energy |
| `read_battery` | 37758 to 37787 | charge, power, energy |

Meter power is **positive when feeding the grid**. Battery power is **positive when charging**.

## Pairing

| Question | Answer |
|---|---|
| Is pairing required? | No |

Some settings answer "no permission" (exception 0x80) until the client signs in. The sign-in is a challenge with HMAC-SHA256; the steps and a test vector are in the spec.

## Writing it

Start, stop, power limit, battery mode, forced charge and feed-in limits are documented, and all are marked advanced. A feed-in limit may be a condition of the grid connection.

## How sure are we?

**Well supported**: registers, scales and signs (vendor documents and an open library agree), and the way to switch Modbus on (vendor guide of 2021).

**Maybe**:

- The sign-in comes from one open library, not from Huawei.
- Port 6607 may want TLS on newer firmware.
- The Bluetooth link was seen in the app, but its framing was not read.

Nothing here was run on hardware by this project.

## References

- <https://github.com/wlcrs/huawei-solar-lib>
- <https://github.com/arboeh/huABus>
