# Dyson Air Purifier

> **Status**: Local discovery and MQTT topic structure documented
> **Protocol**: WiFi (mDNS + local MQTT broker on port 1883)
> **Manufacturer**: Dyson
> **Manufacturer Status**: Active

## Overview

Dyson purifier models advertise a local MQTT broker. The device is the broker,
and topics are scoped by product type and serial number. The broker login is the device serial
plus a hash of the Wi-Fi password printed on the machine's sticker; models
without a sticker (roughly 2020 onward) get the same credential from the MyDyson
account instead. No button press or pairing window is involved.

## Discovery

Browse `_dyson_mqtt._tcp.local.` on port 1883. The instance name is
`<productType>_<serial>`, such as `438_XXX-US-XXXXXXXX`. Take both values from
there, not from the hostname.

Use:

```bash
python scripts/dyson_discover.py --timeout 5
```

## MQTT Topics

| Topic | Direction | Description |
|---|---|---|
| `<productType>/<serial>/status/current` | Subscribe | Current purifier state |
| `<productType>/<serial>/status/connection` | Subscribe | Connection/availability state |
| `<productType>/<serial>/command` | Publish | Power, mode, fan, oscillation, humidifier commands |

## Commands and readings

Every command is a JSON message on the command topic. State changes use
`STATE-SET` with the keys to change, and the keys depend on the product type:

| Generation | Product types | Power | Auto mode | Speed |
|---|---|---|---|---|
| Link | 455, 469, 475 | `fmod` = `FAN` / `OFF` | `fmod` = `AUTO` | `fnsp` = `0001`-`0010` |
| Later | 358, 438 and 527 (and their E and K versions), 520, 664 | `fpwr` = `ON` / `OFF` | `auto` = `ON` / `OFF` | `fnsp` = `0001`-`0010` |

Later machines report either `ON`/`OFF` or `OION`/`OIOF` for oscillation; send
back the same style. These keys come from libdyson and the vendor app and have
not been tried on hardware by this project.

Home Assistant removed its built-in Dyson integration in 2024.1. The maintained
custom integration is [`ha-dyson`](https://github.com/libdyson-wg/ha-dyson).

Machine-readable spec: `device-specs/devices/dyson-air-purifier.yaml`

