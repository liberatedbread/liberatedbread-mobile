# Growatt Inverters

> **Status**: Spec Available (untested)
> **Protocol**: Modbus TCP, RS485, BLE
> **Manufacturer**: Growatt

## Overview

Solar and storage inverters. A client can read power, voltages, energy and
faults over Modbus, through a ShineWiFi-X stick or at the RS485 port.

## Initial Setup

Give the ShineWiFi-X stick a fixed address in ShinePhone. Then connect to it with
Modbus TCP. Older stick firmware does not offer this.

**Factory reset**: the stick has a reset button. The steps were not recorded.

## Protocol Summary

Function 4, from register 0. 32-bit values have the high word first.

| Register | Value | Scale |
|----------|-------|-------|
| 0 | State: 0 waiting, 1 normal, 3 fault | |
| 1 | PV power, 32-bit | 0.1 W |
| 35 | Output power, 32-bit | 0.1 W |
| 37 | Grid frequency | 0.01 Hz |
| 38 | Grid voltage | 0.1 V |
| 53 | Energy today, 32-bit | 0.1 kWh |
| 55 | Energy total, 32-bit | 0.1 kWh |
| 93 | Temperature | 0.1 C |

The installer app uses an encrypted frame to the stick, over Bluetooth or over
TCP port 5280 on the stick's hotspot. The spec has the layout.

## How sure are we?

- **From Growatt's documents**: the registers and Modbus TCP through the stick.
- **Read in the app's code**: the stick frame and its key.
- **Maybe**: port 502, and the worked-out first Bluetooth message.
- **Unknown**: the stick's Bluetooth name.

## References

- [Growatt: Single Device Control via Modbus TCP](https://community.growatt.com//upload/file/Single_Device_Control_via_Growatt_Modbus_TCP.pdf)
- [Growatt Modbus RTU protocol II, V1.24](https://raw.githubusercontent.com/johanmeijer/grott/master/documentatie/Growatt-Inverter-Modbus-RTU-Protocol-II-V1-24-English-new.pdf)
- [johanmeijer/grott](https://github.com/johanmeijer/grott)
- [OpenInverterGateway](https://github.com/OpenInverterGateway/OpenInverterGateway)

See `device-specs/devices/growatt-inverter.yaml` for the full spec.
