# Tramex Data Loggers and Moisture Meters

> **Status**: Spec Available (untested)
> **Protocol**: BLE
> **Manufacturer**: Tramex
> **Manufacturer Status**: Active

## Overview

Humidity and temperature loggers (DL-RHTA, DL-RHTX) and moisture meters (MEX5, CMEX5, ME5,
CME5, SMM5). They broadcast their readings, so an app only has to listen. Connecting is
needed only to start, stop or download a logger, to change the wood species stored on some
meters, or to put the Feedback Link hub on Wi-Fi.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | `ble_direct`; `ble_provisioning` for the hub's Wi-Fi |
| Confidence | medium (from the vendor's app, not tried) |

Switch it on and scan. No account, PIN or reset was found.

The hub takes a Wi-Fi name and password over Bluetooth. The password is sent unencrypted, and
the app can read it back.

## Pairing

None found.

## Protocol Summary

Readings are in manufacturer data with company ID `0xAA05`. Offsets include those two bytes,
and numbers are low byte first.

| Offset | Value |
|---|---|
| 8, 12 | Humidity, probe humidity: raw × 100 / 65535 % |
| 10, 14 | Temperature, probe temperature: raw × 175 / 65535 − 45 °C |
| 20 | Low half: 0 or 1 is a logger, 2 a meter, 3 the hub |
| 25 | Logger: battery percent, with the top bit set while logging |

A raw value of 0 means there is no reading. The moisture reading needs a conversion that
depends on the meter and the chosen material; it is in the spec.

Loggers have a service, `200d5fa1-a000-4447-94c0-203a51447207`, for the interval, the start
time, starting, stopping and downloading. Downloaded entries carry no time: add the entry's
index times the interval to the start time.

Some meters have a service, `972b26ae-caa2-4f34-9cd2-375563443017`, that holds their list of
wood species as numbers. The names are not listed in the spec.

See `device-specs/devices/tramex-moisture-meters.yaml` for the full spec.
