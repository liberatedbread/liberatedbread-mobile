# homerunPET Wi-Fi Appliances

> **Status**: Identify-only (untested)
> **Protocol**: BLE for setup, then the vendor cloud
> **Manufacturer**: homerunPET
> **Manufacturer Status**: Active

## Overview

Wi-Fi feeders, litter boxes and dryers. Bluetooth is used only for setup. No local control was found.

## Hardware

| Property | Value |
|----------|-------|
| Radio | Bluetooth LE and Wi-Fi |
| Advertised name | Starts `HOMERUN` |
| Setup service | `ace0` on the newest models |

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes |
| Method | `ble_provisioning` |
| Passphrase protection | unknown |
| Confidence | low |

1. Put the appliance in setup mode, as its manual says.
2. Connect, ask for an MTU of 512 and turn on indications on fc01.
3. Write the encrypted Wi-Fi settings in parts. Expect: answers with d set to 1, 2, 3 and probably 4, or an error in e.

**Factory reset**: No reset steps were found.

## Pairing

The newest models encrypt the setup data with a secret for each product. Only the vendor's cloud gives it out, and it is not published here.

## Protocol Summary

```
cc 33 | length | numbers u16 | data | checksum
```

Replies start `33 cc`. The data is encrypted JSON. The answers count from 1 (joining Wi-Fi) to 3 (reporting), and probably 4 (done). Older models use Espressif BluFi or an EZVIZ module.

See `device-specs/devices/homerunpet-appliances.yaml` for every field.

## How sure are we?

Low to medium. It was read from one app. Which model uses which method is not known.

Still unknown:

- Local control. None was found.
- Product secrets. They are left out on purpose.
- The EZVIZ setup protocol.

## References

- [ha-homerunpet](https://github.com/Folkerist/ha-homerunpet)
