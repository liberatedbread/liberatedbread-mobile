# APsystems ECU Solar Gateway

> **Status**: Spec available, untested against hardware
> **Protocol**: Wi-Fi or Ethernet, text commands on TCP port 8899. Web page and Modbus TCP on some models
> **Manufacturer**: APsystems
> **Manufacturer Status**: Active

## Overview

The ECU collects readings from APsystems microinverters. It answers short text
commands on the home network, with no sign-in and no account.

The machine-readable contract is
[`apsystems-ecu.yaml`](https://github.com/liberatedbread/liberatedbread-protocol-specs/blob/main/device-specs/devices/apsystems-ecu.yaml).

**Does mine fit?** ECU-R, ECU-R-Pro, ECU-B and ECU-C should. The first digits of
the ECU ID tell them apart: 2160, 2162, 2163 and 215. ECU-3 (2030) is not covered.

## Reading values

1. Open TCP port 8899 and send `APS1100160001END` and a line feed.
2. Take the 12-digit ECU ID from byte 13 of the reply. Power, energy today and
   energy in total are in the same reply.
3. Close, open again and send `APS1100280002<ecu-id>END` for each inverter's
   power, voltage, frequency and temperature.

Bytes 5 to 8 of each frame are its length in decimal digits, without the line
feed. Use one connection for each command. Every 5 minutes is enough.

## Changing settings

ECU-R-Pro and ECU-C have web forms that switch inverters, limit panel power and
set zero export. ECU-R, ECU-R-Pro and ECU-C can also speak SunSpec Modbus on TCP
port 502, once it is turned on in EMA Manager. These commands are marked advanced,
because they cut solar production until they are set back.

## Initial setup

| Property | Value |
|---|---|
| Setup required | Yes, once |
| Ethernet | Plug it in. ECU-B has no socket |
| Setup Wi-Fi | `ECU_` and digits, for one hour after holding the AP button |
| Setup password | `88888888` by default. The ECU-C manual says it has none |
| Confidence | Medium (manuals) |

Give the gateway a fixed address in the router. It does not announce itself.

**Factory reset**: in the spec, from the manual.

## Pairing

None.

## How sure are we?

**Well supported.** The three read commands and their layouts. Two open
integrations and the maker's apps agree.

**Maybes.**

- The signal byte: one source calls it percent, another dBm.
- Inverter type 05: one source reads 21 bytes, two read 27.
- Power history, energy history, alarms and network settings come from the maker's
  app only.
- Which gateways send reply layout 02 or version 12 is not known.

## References

- [HAEdwin/homeassistant-apsystems_ecu_reader](https://github.com/HAEdwin/homeassistant-apsystems_ecu_reader)
- [ksheumaker/homeassistant-apsystems_ecur](https://github.com/ksheumaker/homeassistant-apsystems_ecur)
- [SunSpec Modbus, Rev 3.3](https://global.apsystems.com/wp-content/uploads/2025/01/SunSpec-Modbus.pdf)
