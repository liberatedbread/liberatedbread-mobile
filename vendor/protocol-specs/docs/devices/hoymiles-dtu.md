# Hoymiles DTU and HMS-W Microinverter

> **Status**: Spec available, untested against hardware
> **Protocol**: Wi-Fi or Ethernet, protobuf on TCP port 10081. Modbus on DTU-Plus
> **Manufacturer**: Hoymiles
> **Manufacturer Status**: Active

## Overview

A DTU collects readings from Hoymiles microinverters. HMS-W microinverters have
one built in. Both answer on the home network with no sign-in and no account.

The machine-readable contract is
[`hoymiles-dtu.yaml`](https://github.com/liberatedbread/liberatedbread-protocol-specs/blob/main/device-specs/devices/hoymiles-dtu.yaml).

**Does mine fit?** Users of the open library report HMS-400W to HMS-2000DW,
DTU-WLite, DTU-Pro, DTU-Pro-S and some hybrid inverters. HM and HMS inverters
without Wi-Fi need a radio instead, as in OpenDTU.

## Reading values

Each message on TCP port 10081 is a 10-byte header and a protobuf message:

| Bytes | Meaning |
|---|---|
| 0–1 | `HM` |
| 2–3 | Message type, such as `A3 11` |
| 4–5 | Sequence number |
| 6–7 | CRC-16/MODBUS of the message, high byte first |
| 8–9 | Length of the whole frame |

1. Send `A3 01`. The reply gives the serial number and, on newer firmware, a
   16-byte seed.
2. Send `A3 11`. The reply gives power, energy, grid and panel readings.

Use one connection for each request. **Ask every two minutes or less often.** Below
about 32 seconds the device stops reaching the maker's cloud. An HMS-W inverter is
off at night.

Firmware V01 encrypts messages with AES-128-GCM. The key comes from the seed, so a
client needs nothing from the owner. The spec has the steps and a test vector.

The settings reply (`A3 09`) contains the home Wi-Fi password. Do not log it.

## Changing settings

The spec has on, off, restart and power limits, all marked advanced. The lasting
limit wears the device's memory. Use the temporary one for regular changes.

## Modbus on DTU-Plus

DTU-Plus-C and DTU-Plus-S-C also speak Modbus over RS485 and on TCP port 502. The
registers are from the maker's own document.

## Initial setup

| Property | Value |
|---|---|
| Setup required | Yes, once |
| Setup Wi-Fi | `DTUL-`, `DTUP-` or `DTUBI-` and digits |
| Setup password | None at first on `DTUL-` and `DTUP-`. Printed on the unit for `DTUBI-` |
| App | S-Miles Installer |
| Confidence | Medium (manuals) |

**Lost password on an HMS-W**: switch the grid supply off for 5 to 10 seconds, on
for 5 to 10 seconds, then off and on again. The LED flashes.

Give the device a fixed address in the router. It does not announce itself.

## Pairing

None.

## How sure are we?

**Well supported.** The frame, the encryption and the scales of the readings, from
one open library that many people use. The Modbus registers, from the maker.

**Maybes.**

- Everything on port 10081 rests on that one library.
- How long the temporary limit lasts.
- Hybrid inverters: the signs of battery power and some units.
- The apps name a Bluetooth service. Nobody has studied it.
- What the reset button on a DTU does.

## References

- [suaveolent/hoymiles-wifi](https://github.com/suaveolent/hoymiles-wifi)
- [suaveolent/ha-hoymiles-wifi](https://github.com/suaveolent/ha-hoymiles-wifi)
