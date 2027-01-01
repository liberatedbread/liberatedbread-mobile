# Sub-Zero, Wolf and Cove appliances

> **Status**: Spec Available (untested)
> **Protocol**: BLE
> **Manufacturer**: Sub-Zero Group
> **Manufacturer Status**: Active

## Overview

Sub-Zero fridges, Wolf ovens and Cove dishwashers talk JSON over Bluetooth. A client
pairs with a PIN from the display, opens the channel with the same PIN, and reads or
sets named fields.

The facts come from one open client that works on its users' appliances.

Machine-readable spec: `device-specs/devices/subzero-wolf-cove-ble.yaml`. Where this
page and the spec disagree, the spec wins.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | `ble_direct` |
| Passphrase protection | not_applicable |
| Confidence | medium |

!!! warning
    The same channel can change the temperature of a running oven. Do not set oven fields from a distance.

1. Start pairing on the appliance, so that it shows a six-digit PIN.
2. Connect and pair with that PIN.
3. Discover the services again.
4. Turn on indications for d6, then write unlock_channel with the PIN to d5 and to d6.
5. Write get_async to d6.

## Commands

Every command is one line of JSON.

| Command | To | Does |
|---------|----|------|
| `unlock_channel` with `pin` | `…d5` and `…d6` | Opens the channel |
| `get_async` | `…d6` | Reads the state and starts pushes |
| `set` with one field | `…d5` | Changes a field |
| `display_pin` | `…d5` | Shows the PIN |

Temperatures are in °F. The spec lists the fields for fridges, dishwashers and ovens.

## How sure are we?

- **Well supported:** the UUIDs, the pairing order, the JSON commands and the fields listed here. The client uses them every day. `cav_set_temp` changes the target of an oven that already runs. It is ignored while the oven is off. Start the oven at its panel: no client turns it on over Bluetooth.
- **Less sure:** which appliance has which field. Read the state first and offer only what is there.
- **Untested even by the client's author:** resetting the air filter counter.
- **Not known:** what the appliance advertises. Search by address or check the service after connecting.

## References

- [esphome-subzero-ble](https://github.com/JonGilmore/esphome-subzero-ble): ESPHome
  component, with the tested models and field lists.
- [subzero-ble-homeassistant](https://github.com/eyal0/subzero-ble-homeassistant): Home
  Assistant integration.
