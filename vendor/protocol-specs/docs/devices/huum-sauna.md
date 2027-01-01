# HUUM UKU WiFi Sauna Controller

> **Status**: Identify-only (untested)
> **Protocol**: TCP to a server
> **Manufacturer**: HUUM

## Overview

The Wi-Fi controller of HUUM sauna heaters. It calls a server on the internet. A
server at home can take its place.

## Initial Setup

Set the controller up with the HUUM app. Then make your router answer
`api.huum.eu` with the address of your own server, and listen on TCP port 6969.

**Factory reset**: not recorded.

**Safety**: message `07` starts the heater and is an advanced command — starting
a sauna from far away can cause a fire, so a person must check the sauna first.
It is not bound to an entity, so one tap cannot start heat by accident.

## Protocol Summary

The messages are short and not encrypted. The first byte is the kind.

| Kind | Meaning |
|------|---------|
| `0b` | Hello from the controller |
| `02` | Set how often it reports |
| `09` | Temperature and state |
| `07` | Heater on or off |

## How sure are we?

- **Tested by another developer on a real controller**: the port and messages,
  including the heater-on message (`07`) layout, which is documented as advanced.
- **Maybe**: the names of the three states.
- **Does not work**: firmware 4.4.18.0-4, as that developer reports.
- **Unknown**: four bytes of the heater message.

## References

- [huum-controller](https://github.com/kpalang/huum-controller)

See `device-specs/devices/huum-sauna.yaml` for the full spec.
