# JBD / Xiaoxiang Smart BMS (BLE)

> **Status**: Spec Available (unverified) — active; ships in countless LiFePO4 packs
> **Protocol**: BLE
> **Manufacturer**: Shenzhen Jiabaida (JBD) — many LiFePO4 pack rebrands (Overkill Solar, LIONTRON, ECO-WORTHY, ...)
> **Manufacturer Status**: Active

## Overview

JBD (Xiaoxiang) battery-management systems inside many rebranded LiFePO4 packs (Overkill Solar, LIONTRON, ECO-WORTHY). Local BLE, UART, RS-485 or RS-232, no cloud.

## Protocol Summary

GATT service 0xFF00 (notify 0xFF01, write 0xFF02) is shared with Bluetti, so manually select the candidate and prove identity with a read-only 0x03 exchange before writes. Requests checksum register + length + data (excluding `DD`, `A5`, checksum and `77`); responses checksum status + length + data, without the register byte. Reassemble notifications to `4 + length + 3` bytes before terminator/CRC validation. Request vectors are `DD A5 03 00 FF FD 77`, `DD A5 04 00 FF FC 77`, and `DD A5 05 00 FF FB 77`.

Read 0x03 basic info (voltage, current, SOC, FET status, temps), 0x04 cell voltages. Current is signed BE at payload offset 2, negative = discharge; remaining/design capacities are unsigned BE at offsets 4/6. Operation-status is payload byte 20 (whole-frame byte 24). Its bit 7 selects 100 mA/100 mAh on firmware implementing that flag; otherwise current and both capacities use 10 mA/10 mAh. Cycle count, production date, balance and protection flags, SOC, cell count and probe count follow, with temperatures from payload offset 23 as `(raw - 2731) / 10` °C. Register 0xAA holds the protection counters.

A sleeping board ignores the first frame, so send it again if there is no reply.

FET control is register 0xFB on newer firmware and 0xE1 on older; it does not need factory mode. Protection settings do.

There are two password schemes. Registers 0x06 (pair) and 0x07 (change) take six digits as raw values 0-9 in ordinary `DD` frames. The separate `FF AA` exchange takes ASCII digits and ends in a one-byte checksum, with no `77` terminator.

See `device-specs/devices/jbd-xiaoxiang-bms-ble.yaml` for the full machine-readable spec.

## Lossigy batteries

Lossigy batteries speak this protocol too. This is from the Lossigy app's code and a community list. We have not
tried one.

## References

- <https://gitlab.com/bms-tools/bms-tools/-/blob/master/JBD_REGISTER_MAP.md>
- <https://github.com/syssi/esphome-jbd-bms>
- <https://github.com/kolins-cz/Smart-BMS-Bluetooth-ESP32>
