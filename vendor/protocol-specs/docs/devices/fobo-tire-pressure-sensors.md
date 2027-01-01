# FOBO tire pressure sensors

> **Status**: Spec Available (untested)
> **Protocol**: BLE
> **Manufacturer**: Salutica (FOBO)
> **Manufacturer Status**: Active

## Overview

FOBO sensors send tire pressure, temperature and battery in their advertisements. Anyone in range can read them without a connection. The older bike and car sensors share one layout. The newer ones have another.

!!! warning "Do not rely on this for safe driving"
    Check the tire pressure with a gauge. A wrong decode can show a good value for a flat tire.

## Hardware

| Property | Value |
|---|---|
| Radio | Bluetooth LE |
| Advertised service | `0000eefe-0000-1000-8000-00805f9b34fb`, `0000ee00-0000-1000-8000-00805f9b34fb`, `0000faf0-0000-1000-8000-00805f9b34fb` |

## Initial Setup

| Property | Value |
|---|---|
| Setup required | No |
| Method | `ble_direct` |
| Passphrase protection | not_applicable |
| Confidence | low |

This only reads. To take ownership, use the vendor app.

1. Mount the sensor, or turn the wheel, to wake it up.
2. Scan for the three services and read the bytes in protocol_details.advertisement. Expect: A pressure between 30 and 701 kPa.

**Factory reset**: No reset steps were found.

**New phone or network**: Nothing ties the device to one phone as far as we know.

## Pairing

Reading advertisements needs no pairing. A connection probably needs the keys of the owner.

## Protocol Summary

| Service | Characteristic | Access | Role |
|---|---|---|---|
| Ownership `0000fbe0-0000-1000-8000-00805f9b34fb` | `0000fbe1-0000-1000-8000-00805f9b34fb` | read | Id |
| Ownership `0000fbe0-0000-1000-8000-00805f9b34fb` | `0000fbe2-0000-1000-8000-00805f9b34fb` | read, notify | State |
| Ownership `0000fbe0-0000-1000-8000-00805f9b34fb` | `0000fbe3-0000-1000-8000-00805f9b34fb` | read, write | User id |
| Ownership `0000fbe0-0000-1000-8000-00805f9b34fb` | `0000fbe4-0000-1000-8000-00805f9b34fb` | write | Key |
| Ownership `0000fbe0-0000-1000-8000-00805f9b34fb` | `0000fbe5-0000-1000-8000-00805f9b34fb` | write | Release key |
| Ownership `0000fbe0-0000-1000-8000-00805f9b34fb` | `0000fbe7-0000-1000-8000-00805f9b34fb` | write | Action |
| Car sensor `0000ee00-0000-1000-8000-00805f9b34fb` | `0000ee03-0000-1000-8000-00805f9b34fb` | read | System id |
| Car sensor `0000ee00-0000-1000-8000-00805f9b34fb` | `0000ee04-0000-1000-8000-00805f9b34fb` | read, write | Sensor id |
| Car sensor `0000ee00-0000-1000-8000-00805f9b34fb` | `0000ee0f-0000-1000-8000-00805f9b34fb` | read, write | Advertising interval in slow mode |
| Bike sensor `0000eefe-0000-1000-8000-00805f9b34fb` | `0000ee04-0000-1000-8000-00805f9b34fb` | read, write | Sensor id |
| Bike sensor `0000eefe-0000-1000-8000-00805f9b34fb` | `0000ee05-0000-1000-8000-00805f9b34fb` | write | Pressure limits |
| Bike sensor `0000eefe-0000-1000-8000-00805f9b34fb` | `0000ee07-0000-1000-8000-00805f9b34fb` | write | Battery and temperature limit |
| Bike sensor `0000eefe-0000-1000-8000-00805f9b34fb` | `0000ee0b-0000-1000-8000-00805f9b34fb` | write | Power mode |
| Bike sensor `0000eefe-0000-1000-8000-00805f9b34fb` | `0000ee0f-0000-1000-8000-00805f9b34fb` | read, write | Advertising interval in slow mode |
| In-car unit `0000eeff-0000-1000-8000-00805f9b34fb` | `0000ee02-0000-1000-8000-00805f9b34fb` | read | Tire data |
| In-car unit `0000eeff-0000-1000-8000-00805f9b34fb` | `0000ee05-0000-1000-8000-00805f9b34fb` | read, write | Front pressure limit |
| In-car unit `0000eeff-0000-1000-8000-00805f9b34fb` | `0000ee06-0000-1000-8000-00805f9b34fb` | read, write | Rear pressure limit |
| In-car unit `0000eeff-0000-1000-8000-00805f9b34fb` | `0000ee07-0000-1000-8000-00805f9b34fb` | read, write | Battery and temperature limit |
| In-car unit `0000eeff-0000-1000-8000-00805f9b34fb` | `0000ee08-0000-1000-8000-00805f9b34fb` | read, write | Front tire id |
| In-car unit `0000eeff-0000-1000-8000-00805f9b34fb` | `0000ee09-0000-1000-8000-00805f9b34fb` | read, write | Rear tire id |
| In-car unit `0000eeff-0000-1000-8000-00805f9b34fb` | `0000ee0c-0000-1000-8000-00805f9b34fb` | read, write | Sensitivity |
| Signal strength `0000fba0-0000-1000-8000-00805f9b34fb` | `0000fba1-0000-1000-8000-00805f9b34fb` | read, notify | Signal strength |
| Movement `0000fbb0-0000-1000-8000-00805f9b34fb` | `0000fbb1-0000-1000-8000-00805f9b34fb` | read, notify | Movement state |
| Movement `0000fbb0-0000-1000-8000-00805f9b34fb` | `0000fbb2-0000-1000-8000-00805f9b34fb` | read | First movement |
| Movement `0000fbb0-0000-1000-8000-00805f9b34fb` | `0000fbb3-0000-1000-8000-00805f9b34fb` | read | Last movement |
| Movement `0000fbb0-0000-1000-8000-00805f9b34fb` | `0000fbb4-0000-1000-8000-00805f9b34fb` | write | Reset movement |
| Battery `0000180f-0000-1000-8000-00805f9b34fb` | `00002a19-0000-1000-8000-00805f9b34fb` | read | Battery level |

For an older bike or car sensor (raw advertisement, bytes 5 and 6 are `fe ee` or `00 ee`):

| Byte | Value |
|---|---|
| 18 | Temperature in Celsius, plus 50 |
| 19-20, low 10 bits | Pressure in kPa, high byte first |
| 19-20, upper 6 bits | Battery, times 100, probably mV |

For a newer sensor (bytes 5 and 6 are `f0 fa`). Each pair is high byte first:

| Byte | Value |
|---|---|
| 17-18, low 7 bits | Temperature in Celsius, plus 40 |
| 17-18, next 7 bits | Battery. Times 10, plus 2000, probably mV |
| 19-20, low 11 bits | Pressure in kPa |
| 19, top bit | The wheel turns |

See `device-specs/devices/fobo-tire-pressure-sensors.yaml` for every field.

## How sure are we?

Well supported:

- The three service numbers. The app scans for them.

Maybes:

- The pressure and temperature positions. They come from the app and no sensor was read.
- That the battery number is in millivolts.

Still unknown:

- The layout of tire data in the in-car unit.
- The unit of the battery number.

## References

No public page about this protocol was found in the research.
