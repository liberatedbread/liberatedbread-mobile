# b-parasite Soil Sensor

> **Status**: Spec Available (unverified) — active; open by design (BTHome v2)
> **Protocol**: BLE
> **Manufacturer**: rbaron (open-source project)
> **Manufacturer Status**: Active

## Overview

b-parasite is an open-source (nRF52) BLE soil-moisture sensor that also reports air temp/humidity, light and battery. Its default firmware broadcasts in BTHome v2 — decode per the BTHome v2 reference. Passive and non-connectable, no pairing, no cloud. By default it advertises for about 1 s every 10 minutes, so scan continuously.

## Protocol Summary

Default: BTHome v2 in service data UUID 0xFCD2, keyed by MAC. Default firmware emits battery 0x01 (u8 %), temperature 0x02 (s16 LE, 0.01 °C), illuminance 0x05 (u24 LE, 0.01 lux), voltage 0x0C (u16 LE, 0.001 V), one-byte humidity 0x2E and one-byte moisture 0x2F (both 1 %). The 0x03/0x14 BTHome alternatives are not this firmware's defaults. The payload is never encrypted. Illuminance is always sent but means nothing on a board with no light sensor (revision 1.0.0).

Two other encodings are build options: BTHome v1 (service data UUID 0x181C) and a legacy custom advertisement (0x181A, big-endian, decoded by the ESPHome b_parasite component). The spec gives the byte layout of both, read from the firmware source and not yet checked against a capture.

See `device-specs/devices/b-parasite-ble.yaml` for the full machine-readable spec.

## References

- <https://github.com/rbaron/b-parasite>
- <https://esphome.io/components/sensor/b_parasite.html>
