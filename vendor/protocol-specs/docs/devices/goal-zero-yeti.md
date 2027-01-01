# Goal Zero Yeti Power Station

> **Status**: Spec available, untested against hardware
> **Protocol**: Wi-Fi, JSON over HTTP (older models). Bluetooth Low Energy (6th generation)
> **Manufacturer**: Goal Zero
> **Manufacturer Status**: Active

## Overview

Yeti battery packs come in two generations that talk in different ways.

The machine-readable contract is
[`goal-zero-yeti.yaml`](https://github.com/liberatedbread/liberatedbread-protocol-specs/blob/main/device-specs/devices/goal-zero-yeti.yaml).

| Generation | Models | Local access |
|---|---|---|
| Older Wi-Fi | 1400 and 3000 Lithium, 1000X, 1500X, 3000X, 6000X | Web API. Bluetooth in pairing mode |
| 6th | 300, 500, 700, 1000, 1500, PRO 2000, PRO 4000 | Bluetooth |

The Alta fridges have [their own page](goal-zero-alta-fridge.md).

## Older models: web API

Port 80, JSON, no sign-in. It works on the Yeti's own Wi-Fi, at the address in the
spec under `softap.gateway_ip`. The Wi-Fi password is `GOALZERO` until somebody
changes it.

- `GET /state` gives battery level, power in and out, temperature and outputs.
- `POST /state` with `{"acPortStatus":1}` turns the AC outlets on. `v12PortStatus`
  and `usbPortStatus` work the same way, and 0 turns them off.
- `GET /sysinfo` gives the model and firmware.

Anyone on the same network can send these, including the reset.

## Bluetooth

Both generations use the remote call service of Mongoose OS:

1. Write the length of the JSON text as 4 bytes, high byte first.
2. Write the JSON, such as `{"id":1,"method":"status"}`.
3. Read the reply length, then the reply.

The 6th generation has `status`, `config`, `device` and `lifetime`. Older models
have `state`, `sysinfo` and `wifi`.

## Initial setup

| Property | Value |
|---|---|
| Setup required | Only to use the home network |
| Older models | Hold the Wi-Fi button for about 3 seconds, then join the Yeti's Wi-Fi |
| 6th generation | Press PAIR, then use the app |
| Confidence | Medium (user guides) |

**Factory reset**: hold UNITS and INFO for 3 seconds on the X series, or LIGHT and
INFO on the 300, 500 and 700.

## Pairing

No Bluetooth PIN or bond is used by the app.

## How sure are we?

**Well supported.** Reading and switching outputs over the web API. Home Assistant
does it.

**Maybes.**

- The web API on the home network. Users say it works, but the files inside
  firmware 1.7.6 and 1.9.5 turn it on only in pairing and direct mode.
- Everything about Bluetooth comes from the app.
- Switching an output on a 6th generation unit: we put that message together from
  pieces, so it is marked as a guess.
- Factory reset over the web: one source says POST, another GET, and the path is
  missing from firmware after 0.7.2. Use the buttons.

## References

- [Goal Zero Yeti local Wi-Fi REST API](https://blog.nicholasandre.com/goal-zero-yeti-local-wifi-rest-api/)
- [tkdrob/goalzero](https://github.com/tkdrob/goalzero)
- [Home Assistant: Goal Zero Yeti](https://www.home-assistant.io/integrations/goalzero/)
- [User guides](https://goalzero.com/pages/user-guides)
