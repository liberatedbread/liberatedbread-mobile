# Anker SOLIX home energy (Modbus)

> **Status**: Spec Available (untested)
> **Protocol**: Wi-Fi / Ethernet, Modbus TCP
> **Manufacturer**: Anker
> **Manufacturer Status**: Active

## Overview

Home batteries, a smart plug and a smart meter from Anker that answer Modbus TCP on the home
network. The maker supports this.

Reading is harmless. Writing changes how the battery works and how much power goes to the grid.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes |
| Method | `cloud_account` |
| Switch | Modbus TCP in the Anker app |
| Local port | 502 |
| Confidence | medium (not tried by this project) |

Add the device to the Anker app. Turn on Modbus TCP under Settings, Third-Party Control. After
that no cloud is needed.

## Pairing

None. Modbus has no password, so use a network you trust.

## Protocol Summary

| Registers | Content |
|---|---|
| 32768 | Product code |
| 10000 to 10039 | Battery, solar, house and grid |
| 10064 | Work mode |
| 30029 to 30037 | Smart plug |
| 30047 | Smart plug switch |
| 10630 to 10665 | Smart meter |
| 60000 to 60003 | Battery level limits |

Numbers are sent high byte first. Battery power is negative while charging, and grid power is
negative while selling.

See `device-specs/devices/anker-solix-modbus.yaml` for the full spec.

## How sure are we?

Fairly sure. The maker's integration and its X1 document agree where both list a register. The
full first block comes from the X1 document, so a battery model may not fill all of it. We did not
read the EV charger document.

The inverter-limit registers (10069, 10070, 10073–10079) that switch off or cap the inverter and its
grid export are documented as advanced: read and save the current values first. The spec lists
their values from the X1 document.

## References

- [ha-anker-solix-official](https://github.com/anker-charging/ha-anker-solix-official)
- [SOLIX X1 Modbus Protocol](https://support.ankersolix.com/s/article/Anker-SOLIX-X1-Series-Modbus-Protocol)
- [SOLIX V1 EV Charger Modbus Protocol](https://support.ankersolix.com/s/article/Anker-SOLIX-V1-Smart-EV-Charger-Modbus-Protocol)
