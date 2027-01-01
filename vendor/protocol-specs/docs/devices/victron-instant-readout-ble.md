# Victron Instant Readout (BLE)

> **Status**: Spec Available (unverified) — active; Victron published the format
> **Protocol**: BLE
> **Manufacturer**: Victron Energy
> **Manufacturer Status**: Active

## Overview

A read-only BLE telemetry broadcast most modern Victron products emit (MPPT chargers, BMV/SmartShunt monitors, inverters, SmartLithium). Victron itself published the advertisement format — no connection, no cloud.

## Protocol Summary

BLE manufacturer data, company id 0x02E1, record type 0x10, AES-CTR encrypted with a per-device key extracted once from VictronConnect. Instant Readout is off by default: enable it in VictronConnect (first-connect prompt, or the toggle near the bottom of Product info) before looking for records. The 20-byte maximum record length includes the 4-byte record header, so the encrypted body is at most 16 bytes and one AES block decrypts every documented record; the MSB counter starts at zero. The spec gives field layouts for record types 0x01–0x06 and 0x08–0x0D. Solar and battery-monitor voltage are signed 16-bit. Battery Monitor uses a 2-bit AUX selector at bit 64: 0 starter voltage (signed 0.01 V), 1 midpoint voltage (0.01 V), 2 temperature (0.01 K), 3 no AUX. Current starts at bit 66 (signed 22-bit; treat raw `0x1fffff` and `0x3fffff` as unavailable), consumed Ah at bit 88 (unsigned 20-bit then negated), and SOC at bit 108 (unsigned 10-bit). Alarm `0xffff` is a valid full bitmask and AUX `0xffff` is valid input, not universal NA; apply only documented per-field sentinels before sign extension or negation.

See `device-specs/devices/victron-instant-readout-ble.yaml` for the full machine-readable spec.

## References

- <https://communityarchive.victronenergy.com/questions/93919/victron-bluetooth-ble-protocol-publication.html>
- <https://communityarchive.victronenergy.com/storage/attachments/extra-manufacturer-data-2022-12-14.pdf>
- <https://github.com/keshavdv/victron-ble>
