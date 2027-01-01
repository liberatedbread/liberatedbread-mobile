# Generac Mobile Link Generators

> **Status**: Identify-only (untested)
> **Protocol**: Wi-Fi setup, then cloud. Bluetooth on newer models
> **Manufacturer**: Generac

## Overview

Home standby generators with Mobile Link. They work through the Generac cloud. Newer
models also have Bluetooth. We do not know how to get authorised on it, so this
page is only good for finding the device and for Wi-Fi setup.

## Initial Setup

1. Press OFF, then ESCAPE on the generator.
2. Press the down arrow until WIFI or SETUP WIFI flashes, then ENTER.
3. If asked, press the up arrow until YES or REDO WIFI-NOW appears, then ENTER.
4. Wait up to 2 minutes for a countdown and a network name starting with `MLG`.
5. Let the Mobile Link app join it and send your Wi-Fi details.
6. Set the generator back to AUTO.

**Factory reset**: not recorded.

## Protocol Summary

In setup mode the module answers at `192.168.51.1`.

| Module | Base address | Main paths |
|--------|--------------|------------|
| Older (GainSpan, XML) | `/gainspan/system/` | `prov/ap_list`, `config/network`, `firmware/version` |
| Newer (JSON) | `/Generac/api/` | `networks`, `setConfig`, `connect`, `status`, `complete` |

Newer models advertise Bluetooth service `02040000-d3a7-4b20-b612-1c53ef06ab71`.
Further services cover Wi-Fi setup (`0203`), registers (`0206`), engine commands
(`0207`) and logs (`020b`). **The `0207` ones start and stop an engine.** Do not
try them out.

## How sure are we?

- **Read in the app**: the paths, the `MLG` name, the advertised service, the
  numbers of the other services.
- **Maybe**: that all Bluetooth services end like the advertised one.
- **Unknown**: how to get authorised over Bluetooth, and the value layouts.

## References

- [Mobile Link Wi-Fi and Ethernet manual](https://www.generac.com/generaccorporate/media/library/content/parts-accessories/mobile-link-wi-fi-ethernet-installation-manual.pdf)

See `device-specs/devices/generac-mobile-link.yaml` for the full spec.
