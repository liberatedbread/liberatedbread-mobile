# pHin Smart Water Monitor

> **Status**: Partial Spec (advert layout read from two apps; the pH scale is not known; no real advert seen)
> **Protocol**: Bluetooth LE (adverts)
> **Manufacturer**: ConnectedYard (Hayward)
> **Manufacturer Status**: Shut down (service ended 2021-12-20)

## Overview

The pHin floats in a pool or hot tub and measures pH, ORP and temperature. Its server is gone, but the monitor still puts its readings in its Bluetooth advert, so a phone or computer nearby can hear them.

The machine-readable spec is [`device-specs/devices/phin-pool-monitor.yaml`](https://github.com/liberatedbread/liberatedbread-protocol-specs/blob/main/device-specs/devices/phin-pool-monitor.yaml).

## How sure are we?

**Fairly sure.** The name, the company ID 743, the set-up flag and the sample counter. Two unrelated apps read them from the same place.

**One source only.** The ORP, battery and raw temperature fields.

**Maybe.**

- The raw pH number is not pH. It may be a voltage.
- The raw temperature is probably hundredths of a degree C.
- The advert may have 18 or 20 bytes after the company ID.

**Not known.** Whether the Wi-Fi bridge can be pointed at another server.

!!! warning "Not a water test"
    Do not decide if water is safe, or dose chemicals, from these numbers. Use a fresh test kit.

## Protocol Summary

| Item | Value |
|---|---|
| Name | `pHin-xxxx` |
| Company ID | 743 (`0x02E7`) |
| Service | `0000fe63-0000-1000-8000-00805f9b34fb` |
| Bridge service | `c92c815e-a812-4b99-896e-87cd27720000` |
| Commands | One byte after a cap swipe: 5 finishes setup, 7 enters firmware update |

Made-up example, with company ID: `e70290060001bc322e2af00a0000000000000000` gives sample 42, raw pH 700, raw ORP 739, battery 2800 (60 %).

The advert holds a unit identifier in its last bytes. Do not post raw adverts.

## Initial Setup

No setup is needed to listen. To wake the monitor, take off the bottom cap and slide its tip slowly across the water drop mark. The light blinks.

**Bridge reset**: hold a paper clip in the hole on the left side for 15 seconds, until the upper lights flash.

## References

- [iopool: connect a pHin monitor](https://help.iopool.com/en/articles/5842555-how-to-connect-your-phin-xxxx-smart-monitor-to-the-iopool-app)
