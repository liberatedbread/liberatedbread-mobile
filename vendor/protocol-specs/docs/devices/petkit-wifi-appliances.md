# PETKIT Wi-Fi Feeders and Litter Boxes

> **Status**: Identify-only (untested)
> **Protocol**: BLE for setup, then the vendor cloud
> **Manufacturer**: PETKIT
> **Manufacturer Status**: Active

## Overview

Wi-Fi feeders, litter boxes and some fountains. Bluetooth is used only to give them a Wi-Fi network. No local control was found. This page helps to recognise them and describes the setup message.

## Hardware

| Property | Value |
|----------|-------|
| Radio | Bluetooth LE and 2.4 GHz Wi-Fi |
| Advertised names | `Petkit_D4…`, `Petkit_T4…`, `Petkit_A_T6` and more, or `BLUFI` in setup mode |

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes |
| Method | `ble_provisioning` |
| Passphrase protection | plaintext |
| Confidence | low |

1. Put the appliance in Wi-Fi setup mode, as its manual says.
2. Connect and look for service ffff (BluFi) or aaa0 (PETKIT frames).
3. Ask for device information with key 110. Expect: A JSON answer with the same key.
4. Send key 151 with the network, then ask key 112 until it is connected. Expect: status 6 is on Wi-Fi, 7 is server reached, 8 is server failed.

**Factory reset**: See the manual of the model. The steps were not checked.

## Pairing

None. The Wi-Fi password goes over the air in the clear during setup.

## Protocol Summary

Setup is JSON, carried by Espressif BluFi or by PETKIT's own frame:

```
fa fc fd | 46 | control | sequence | length u16 | data | crc16 | fb
```

The length counts the data and the checksum. The control byte is 18, or 38 when more parts follow.

Key 110 asks for device information, 151 sends the Wi-Fi settings, and 112 asks for the status. The settings include the server address, so a local server may be possible. Nobody tried it.

Older feeders use no Bluetooth. They open a Wi-Fi network (names such as `PETKIT_AP_…`) and take the same JSON on 192.168.4.1, TCP port 8001.

See `device-specs/devices/petkit-wifi-appliances.yaml` for every field.

## How sure are we?

Low to medium. It was read from one app. Using another server is a hypothesis.

Still unknown:

- Local control. None was found.
- What the appliance says to its server.
- Which name each model shows in setup mode.

## References

- [Pura Max (T4) manual](https://instructions.petkit.com/App%20Manual/T4/T4_User%20Manual_EN.pdf)
- [homeassistant_petkit](https://github.com/Jezza34000/homeassistant_petkit)
