# De'Longhi Pinguino Bluetooth Remote (Ganymede)

> **Status**: Spec Available (untested)
> **Protocol**: BLE (HID keyboard; the client acts as the remote)
> **Manufacturer**: De'Longhi

## Overview

Some Pinguino air conditioners come with a Bluetooth remote that calls itself
`Ganymede`. Known model: PAC EL112 CST WIFI.

The roles are the reverse of most products. The remote advertises, and the air
conditioner connects to it. A client controls the air conditioner by acting as
the remote.

There is no feedback. Power is a toggle, so a client cannot tell whether the
unit is on.

## Hardware

The open project uses an nRF52840 board for Bluetooth and an ESP32 for Wi-Fi.
Its ESP32-only attempts failed.

## Pairing

1. Advertise as `Ganymede` with flags `01` and services `180a`, `180f`, `181a`.
2. Hold MODE on the air conditioner for about 10 seconds, until a double beep.
3. The air conditioner connects and bonds (legacy Just Works).

It must finish within 60 seconds. After that, advertise with flags `06`. The new
bond takes the place of the real remote.

## Buttons

Send each 8-byte report twice, with no release.

| Button | Report |
|--------|--------|
| Power | `00 00 01 00 00 00 00 00` |
| Down | `00 00 02 00 00 00 00 00` |
| Up | `00 00 04 00 00 00 00 00` |
| Mode | `00 00 08 00 00 00 00 00` |
| Eco | `00 00 10 00 00 00 00 00` |
| Timer | `00 00 20 00 00 00 00 00` |
| Fan | `00 00 40 00 00 00 00 00` |
| Silent | `00 00 80 00 00 00 00 00` |
| Swing | `00 00 00 01 00 00 00 00` |

The real remote also serves its temperature, humidity, pressure and battery
level. You can read them only while it is in pairing mode.

## How sure are we?

**Fairly sure.** One open project controls a real unit this way and recorded a
real pairing. There is no second source.

**Maybe.**

- Up and down: the newest emulator swaps them. The captures say down is `02`.
- Other Pinguino models are not checked.
- It is not known which of the extra services the air conditioner needs.

Nobody on this project has run this against an air conditioner.

## References

- [bdherouville/pinguino-ha-remote](https://github.com/bdherouville/pinguino-ha-remote)
- [Pinguino manual](https://dls.delonghigroup.com/files/docs/5/EN-5715117753.pdf)

See `device-specs/devices/delonghi-pinguino-ble-remote.yaml` for the full spec.
