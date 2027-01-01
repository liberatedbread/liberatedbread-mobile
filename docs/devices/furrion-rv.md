# Furrion Chill App Thermostat

> **Status**: Identify-only (untested)
> **Protocol**: BLE, probably Tuya
> **Manufacturer**: Furrion (Lippert)

## Overview

The FACW12APZA is a wall thermostat for Furrion Chill rooftop air conditioners
in RVs. A phone reaches it over Bluetooth with the Furrion Control app.

**How to control it is not known.** This page records how it pairs and what is
missing. The FACW12CBZA is a different model on the RV-C bus.

## Initial Setup

1. Hold SLEEP/APP for 2 seconds. The icon blinks for up to 5 minutes.
2. Choose the thermostat in the app. It needs an account.

Hold SLEEP/APP for 2 seconds again to remove a phone.

## Bluetooth

The app is a Tuya app with no code of Furrion's own. So the thermostat probably
uses one of Tuya's two layouts:

| Layout | Service | Write | Notify |
|--------|---------|-------|--------|
| Version 4 and later | `fd50` | `00000001-0000-1001-8001-00805f9b07d0` | `00000002-0000-1001-8001-00805f9b07d0` |
| Older | `1910` | `2b11` | `2b10` |

Both are encrypted with keys from Tuya's service. Thousands of other products
use the same numbers, so they do not identify this thermostat.

It also joins the rooftop units by four wires at 9600 baud. The messages there
are not known.

## How sure are we?

**Sure.** The pairing steps, the 12 V supply and the baud rate, from the guide.

**Maybe.** Everything about the Bluetooth services. They follow from the app
being a Tuya app. Nobody has seen the thermostat's advertisement.

A Bluetooth scan next to a thermostat would show its name, product number and
protocol version.

## References

- [FACW12APZA quick start guide](https://lci-support-doc.s3.amazonaws.com/Furrion/ccd-0006003.pdf)
- [Furrion support](https://support.lci1.com/furrion)

See `device-specs/devices/furrion-rv.yaml` for the full spec.
