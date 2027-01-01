# SunPower PVS5 / PVS6

> **Status**: Spec Available (untested)
> **Protocol**: Wi-Fi/LAN
> **Manufacturer**: SunPower (now run by SunStrong)
> **Manufacturer Status**: Shutdown

## Overview

A PVS is the grey box that collects readings from SunPower panels and batteries. It
still answers on the home network after SunPower's bankruptcy. SunStrong, which took
over the app, publishes the local interface.

A client can read solar, grid, home and battery power, and every panel's readings. Two
battery settings can also be written.

Machine-readable spec: `device-specs/devices/sunpower-pvs.yaml`. Where this page and the
spec disagree, the spec wins.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes |
| Method | `none` |
| Passphrase protection | unknown |
| Confidence | medium |

!!! warning
    Two writes change how a home battery is used. Read the current value and keep it
    before changing one.

1. Read the serial number on the label of the box.
2. Look for _pvs6._tcp.local. or _pvs5._tcp.local., or open pvs6.local.
3. GET /auth?login with Basic authentication: user ssm_owner, password the last five
   characters of the serial number.
4. Send the session cookie with every later request.

## Reading values

| Request | Returns |
|---------|---------|
| `GET /auth?login` | A session, from the serial number |
| `GET /vars?match=livedata&fmt=obj` | Solar, grid, home and battery values, in kW and kWh |
| `GET /vars?match=/sys/devices/inverter&fmt=obj` | Every panel |
| `GET /cgi-bin/dl_cgi/devices/list` | The older device list |

Grid power is negative while the house sends power out. Firmware before build 61840
has no login, and answers only on the LAN port of the box, at a fixed address that the spec gives.

## How sure are we?

- **Well supported:** the login, the `/vars` paths, the units and the mDNS names. They come from SunStrong's own document and library.
- **Two sources disagree:** the document calls battery charge a percentage, but its sample is 0.86, which looks like a fraction. Check yours before using it.
- **Less sure:** the older unauthenticated address, which only works from the box's own LAN port, and how much a PVS5 supports.

## References

- [pypvs](https://github.com/SunStrong-Management/pypvs): SunStrong's own Python
  library, with the local API document in doc/.
- [ha-esunpower](https://github.com/smcneece/ha-esunpower): Home Assistant integration
  for old and new firmware.
- [pvs6-liberation](https://github.com/jschwerdtfeger/pvs6-liberation): Notes and tools,
  including the WebSocket feed.
