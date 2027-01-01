# Fellow Stagg EKG Pro

> **Status**: Spec available, untested
> **Protocol**: Wi-Fi, HTTP
> **Manufacturer**: Fellow (active)

## Overview

The Wi-Fi version of the Stagg EKG kettle. It serves its factory command line over plain HTTP with no password. A local client can read everything and control everything.

For the Bluetooth model see [Stagg EKG+](fellow-stagg-ekg.md).

The machine-readable spec is [`fellow-stagg-ekg-pro.yaml`](https://github.com/liberatedbread/liberatedbread-protocol-specs/blob/main/device-specs/devices/fellow-stagg-ekg-pro.yaml).

## Initial setup and pairing

| Property | Value |
|---|---|
| Setup required | Yes, Wi-Fi from the kettle's menu and the Fellow app |
| Found by | Bluetooth name `EKG-` and three hex pairs, then the address it gives there. Or the router |
| Password | None |
| Confidence | Low |

**Factory reset**: the kettle's menu has one. What it clears was not recorded.

## Safety

Anyone on the network can start the heater, with or without water. Keep the kettle on a
network you trust. Heat on, schedule on and the dial press are marked advanced.

## HTTP

`GET /cli?cmd=…` on port 80. Write a plus sign for each space. The answer is an HTML form
and then log text.

| Action | Command |
|---|---|
| State | `state` |
| Settings | `prtsettings` |
| Heat on / off | `ss+S_Heat` / `ss+S_Off` |
| Target, whole °F | `setsettingd+settempr+185` |
| Hold, minutes | `setsetting+hold+30` |
| Pre-boil | `setsetting+boil+1` |
| Chime, 0–10 | `setsetting+chime+5` |

In the state text, `tempr=` is the water and `temprT=` the target, both always in °C.
`mode=S_Heat` means it is heating.

Do not send `heaton`, `gpioset` or the firmware commands. They drive the hardware directly.

## How sure are we?

**Fairly well supported**: the commands in the table. A published integration uses them, and a
second owner published the output.

**Maybe**:

- Setting the target probably does not start the heater by itself. The integration always sends heat on next.
- The meaning of `units`.
- The Wi-Fi set-up steps. They come from menu pictures in the firmware.
- Whether newer firmware still offers the command line.

## References

- [staggassistant](https://github.com/fabiankirchen/staggassistant)
