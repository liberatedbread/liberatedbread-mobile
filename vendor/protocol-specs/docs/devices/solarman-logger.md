# Solarman inverter loggers

> **Status**: Spec Available (untested)
> **Protocol**: Wi-Fi/LAN (TCP) and BLE
> **Manufacturer**: Solarman (IGEN Tech)
> **Manufacturer Status**: Active

## Overview

A Solarman logger sits between a solar inverter and the cloud. On the home network it
accepts Modbus requests, so you can read the inverter without the cloud. You need the
address and the serial number of the logger.

Use the register map of your inverter for the contents. Some loggers may have the local
port switched off.

Machine-readable spec: `device-specs/devices/solarman-logger.yaml`. Where this page and
the spec disagree, the spec wins.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes |
| Method | `softap_http` |
| Passphrase protection | plaintext |
| Confidence | medium |

!!! warning
    Writing to inverter registers can change how it feeds the grid. This spec only
    covers reading.

1. Join the Wi-Fi AP_ and the serial number. The password is on the label.
2. Open the web page of the logger and enter the home network.
3. Send the search text to UDP 48899.

**Factory reset** (from the guides of the LSW-3-C and LSW-4-C, not tried here): hold the Reset
button for 10 seconds, until the READY light flashes fast. Five seconds only restarts the logger.

## Text commands

On UDP 48899, send the search text, wait for the answer, send `+ok`, then the commands. **Every
command must end in a carriage return and a line feed**, for example `AT+VER\r\n`. Answers start
with `+ok`. The Wi-Fi password is set with three values: `AT+WSKEY=<security>,<encryption>,<key>`.

## The V5 frame

`a5`, payload length (2), control code (2), sequence (2), logger serial number (4),
payload, checksum, `15`. All numbers have the low byte first.

A request has control code `10 45` on the wire. Its payload is `02`, fourteen zero
bytes and a Modbus RTU frame. The checksum is the sum of everything between `a5` and
the checksum.

## How sure are we?

- **Well supported:** TCP port 8899 and its frame. Many people use them through open libraries.
- **From the app only:** the Bluetooth services and most text commands.
- **Less sure:** how each logger answers the search. Formats differ by firmware.
- **Not here:** the meaning of registers.

## References

- [pysolarmanv5](https://github.com/jmccrohan/pysolarmanv5): Library with a description
  of the V5 frame.
- [ha-solarman](https://github.com/davidrapan/ha-solarman): Home Assistant integration
  with register maps.
- [deye-inverter-mqtt](https://github.com/kbialek/deye-inverter-mqtt): Bridge for Deye
  inverters. It also knows the text commands.
