# ecobee setup over Bluetooth

> **Status**: Spec Available (untested)
> **Protocol**: BLE
> **Manufacturer**: ecobee
> **Manufacturer Status**: Active

## Overview

ecobee devices use Bluetooth for the first setup. This spec lists every channel and the fields of the messages.

## Hardware

| Property | Value |
|---|---|
| Radio | Bluetooth LE and Wi-Fi |
| Bluetooth name | starts with `ecobee-` or `ecobee Inc. - ` |

## Initial Setup

| Property | Value |
|---|---|
| Setup required | Yes |
| Method | `ble_provisioning` |
| Passphrase protection | unknown |
| Confidence | low |

The messages are known from the app, but nobody here has tried them.

1. Put the device in setup mode on its screen.
2. Connect and read the system information.
3. Send the Wi-Fi details and watch the status.

**Factory reset**: No reset steps were found.

**New phone or network**: Not checked. We expect that new Wi-Fi details can be given without a reset.

## Pairing

The device belongs to an account. Older devices give a public key and take the Wi-Fi details encrypted with it.

## Protocol Summary

| Service | Characteristic | Access | Role |
|---|---|---|---|
| Thermostat `03010000-d3a7-4b20-b612-1c53ef06ab71` | `03010001-d3a7-4b20-b612-1c53ef06ab71` | read | System information |
| Thermostat `03010000-d3a7-4b20-b612-1c53ef06ab71` | `03010002-d3a7-4b20-b612-1c53ef06ab71` | read, notify | Status |
| Thermostat `03010000-d3a7-4b20-b612-1c53ef06ab71` | `03010003-d3a7-4b20-b612-1c53ef06ab71` | write | Command |
| Thermostat `03010000-d3a7-4b20-b612-1c53ef06ab71` | `03010004-d3a7-4b20-b612-1c53ef06ab71` | read, notify | Error |
| Thermostat `03010000-d3a7-4b20-b612-1c53ef06ab71` | `03010005-d3a7-4b20-b612-1c53ef06ab71` | read, write | Wiring |
| Thermostat `03010000-d3a7-4b20-b612-1c53ef06ab71` | `03010006-d3a7-4b20-b612-1c53ef06ab71` | write | Heating and cooling setup |
| Thermostat `03010000-d3a7-4b20-b612-1c53ef06ab71` | `03010007-d3a7-4b20-b612-1c53ef06ab71` | write | Preferences |
| Thermostat `03010000-d3a7-4b20-b612-1c53ef06ab71` | `03010008-d3a7-4b20-b612-1c53ef06ab71` | notify | Registration |
| Thermostat `03010000-d3a7-4b20-b612-1c53ef06ab71` | `03010009-d3a7-4b20-b612-1c53ef06ab71` | read, write | Time |
| Wi-Fi `01010000-d3a7-4b20-b612-1c53ef06ab71` | `01010001-d3a7-4b20-b612-1c53ef06ab71` | read | Wi-Fi information |
| Wi-Fi `01010000-d3a7-4b20-b612-1c53ef06ab71` | `01010002-d3a7-4b20-b612-1c53ef06ab71` | read, notify | Wi-Fi status |
| Wi-Fi `01010000-d3a7-4b20-b612-1c53ef06ab71` | `01010003-d3a7-4b20-b612-1c53ef06ab71` | notify | Networks in range |
| Wi-Fi `01010000-d3a7-4b20-b612-1c53ef06ab71` | `01010004-d3a7-4b20-b612-1c53ef06ab71` | write | Wi-Fi details |
| Wi-Fi `01010000-d3a7-4b20-b612-1c53ef06ab71` | `01010005-d3a7-4b20-b612-1c53ef06ab71` | write | Wi-Fi command |
| Camera `04010000-d3a7-4b20-b612-1c53ef06ab71` | `04010001-d3a7-4b20-b612-1c53ef06ab71` | notify | Camera status |
| Camera `04010000-d3a7-4b20-b612-1c53ef06ab71` | `04010002-d3a7-4b20-b612-1c53ef06ab71` | write | Camera nonce |
| Registration (older devices) `2f3e1139-b49b-476f-8de6-1dcf9ffb7e49` | `356211d2-7e2c-4d00-951c-9a1f26e4b47b` | read, notify | Networks in range |
| Registration (older devices) `2f3e1139-b49b-476f-8de6-1dcf9ffb7e49` | `0eaee495-73f6-4bc6-b920-5bac7faab220` | write | Wi-Fi details |
| Registration (older devices) `2f3e1139-b49b-476f-8de6-1dcf9ffb7e49` | `12b5f11e-f044-4aa6-9875-a6dc4c01c90a` | read, notify | Status |
| Registration (older devices) `2f3e1139-b49b-476f-8de6-1dcf9ffb7e49` | `3f3d5fde-4dfe-486f-97aa-a89a4e1d473b` | read | Public key |
| Registration (older devices) `2f3e1139-b49b-476f-8de6-1dcf9ffb7e49` | `58a43bdc-4881-4b7e-a4ce-fbbeccdf5153` | read, notify | Error |
| Registration (older devices) `2f3e1139-b49b-476f-8de6-1dcf9ffb7e49` | `4645dcb2-947a-4296-ba97-e75b460349ab` | read, notify | Progress |

Newer devices use protobuf. To join a network, write operation 0 (field 1) to `01010005`, read
the list from `01010003`, then write name (1), password (2) and protection (3) to `01010004`.
Watch the state in `01010002`. Older devices use text, and the Wi-Fi details are encrypted with
the RSA key that the device gives.

See `device-specs/devices/ecobee-ble-setup.yaml` for every field.

## How sure are we?

Well supported:

- The names, the UUIDs and the message fields. They are plain in the app.

Maybes:

- If a thermostat still accepts Bluetooth commands after setup.

Still unknown:

- The unit of the target temperatures.
- If the Bluetooth commands work after setup.

## References

No public page about this protocol was found in the research.
