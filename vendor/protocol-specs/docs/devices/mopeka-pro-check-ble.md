# Mopeka Pro Check Tank Sensor

> **Status**: Spec Available (unverified) — active; community-decoded broadcast
> **Protocol**: BLE
> **Manufacturer**: Mopeka Products LLC
> **Manufacturer Status**: Active

## Overview

Mopeka Pro Check ultrasonic tank sensors report a tank's fill level from ultrasonic time-of-flight to the liquid surface. The BLE broadcast is decoded passively (as ESPHome does) — no cloud, no pairing.

## Protocol Summary

Passive broadcast, configured by MAC (press the sync button to surface it); do not activate an automatic scan. The shared Nordic 0x0059 header is not Mopeka identity and 0x0059 alone must never select this spec. The sensor type is `byte0 & 0x7F`; byte 0 bit 7 selects the extended level range. Battery is `V=(raw&0x7F)/32`, percent `clamp((V-2.2)/0.65*100,0,100)` truncated for CR2032 models and `clamp((V-2.5)/0.6*100,0,100)` for Pro Plus; temperature is `(raw&0x7F)-40` °C, and bit 7 of that byte is set by a SYNC press. Level is 14-bit LE across bytes 3–4 (`raw14`, or `16384+(raw14<<2)` in the extended range), quality is byte 4 bits 7–6 (3 HIGH, 2 MEDIUM, 1 LOW, 0 ZERO), and compensated distance is `uint32(raw_level*(0.573045-0.002822*raw_t-0.00000535*raw_t^2))` mm, for propane only: top-down and water models need different maths. Bytes 5–7 repeat the last three octets of the sensor's address, and bytes 8–9 are accelerometer X and Y (signed, divided by 16; unit not established). Tank level derives from distance via tank-shape calibration.

The sensor also accepts connections and has vendor services, but their contents are not documented and no connection is needed for readings. The type table, extended range, Pro Plus battery curve and bytes 5–9 come from static analysis of the vendor app and have not been checked on hardware.

See `device-specs/devices/mopeka-pro-check-ble.yaml` for the full machine-readable spec.

## References

- <https://esphome.io/components/sensor/mopeka_pro_check.html>
