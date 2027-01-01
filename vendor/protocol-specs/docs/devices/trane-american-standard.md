# Trane and American Standard thermostats

> **Status**: Identify-only (untested)
> **Protocol**: BLE
> **Manufacturer**: Trane Technologies
> **Manufacturer Status**: Active

## Overview

The newer Gold and Priority models have a Bluetooth service for setup. A client can recognise
them by it, but not control them: the channel needs certificates and its messages are not known.
Home Assistant controls them through the cloud.

Machine-readable spec: `device-specs/devices/trane-american-standard.yaml`. Where this
page and the spec disagree, the spec wins.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes |
| Method | `ble_provisioning` |
| Passphrase protection | unknown |
| Confidence | low |

1. On the thermostat, open the menu, then **Settings**, **Connect**, **Bluetooth**. Turn
   broadcasting on. *Temporarily On* lasts 24 hours.
2. In the vendor app, add a new device and pick the thermostat by its serial number.
3. Accept the pairing request on the thermostat.
4. Choose the Wi-Fi network and give its password.

To clear schedules, Wi-Fi and the account link, open **Settings**, **Reset** on the
thermostat. The heating and cooling setup stays.

## How sure are we?

- **Well supported:** the service and characteristic UUIDs, from the app.
- **Less sure:** the kind of protection. The app has the building blocks; the order was not worked out.
- **Maybe:** that the service is in the advert. The app connects first and then looks for it.
- **Not known:** any message.

## References

- [Nexia in Home Assistant](https://www.home-assistant.io/integrations/nexia/): Control
  through the cloud.
- [nexia library](https://github.com/bdraco/nexia): Python client for the cloud.
