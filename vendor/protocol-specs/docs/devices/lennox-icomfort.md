# Lennox iComfort S30, E30 and S40 Thermostat

> **Status**: Spec Available (unverified)
> **Protocol**: Wi-Fi (HTTPS, JSON messages with a long poll)
> **Manufacturer**: Lennox Industries
> **Manufacturer Status**: Active

## Overview

A communicating thermostat and its controller. On an S30 or E30 the controller is
the Smart Hub by the furnace. It answers on the home network with no password and
no cloud.

The S40 needs firmware 04.25.0070 or later. The M30 has no local access. The older
iComfort Wi-Fi thermostat is a different product.

Anyone on the network can read and control the thermostat, and its messages hold
the owner's name and address. Keep logs private.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Join Wi-Fi on the thermostat's screen |
| Method | `device_ui` |
| Finding it | The owner gives the IP address; no announcement is known |
| Passphrase protection | not_applicable |
| Confidence | medium |

**Resets** are in the installer menus: Reset thermostat, and Reset Smart Hub. The
second starts the installer setup again. Holding the Smart Hub's button for more
than 5 seconds only restarts it.

## Pairing

| Property | Value |
|----------|-------|
| Pairing required | No |
| Security mode | `none` |
| Bonding | `none` |
| Confidence | medium |

Each client picks its own id. Two clients with the same id take each other's
messages.

## Protocol Summary

HTTPS on port 443, with a self-signed certificate.

| Step | Request |
|------|---------|
| 1. Start | `POST /Endpoints/<app_id>/Connect` |
| 2. Subscribe | `POST /Messages/RequestData`, twice |
| 3. Read, and repeat | `GET /Messages/<app_id>/Retrieve?…&LongPollingTimeout=15` |
| 4. Command | `POST /Messages/Publish`; `{"code":1}` is success |
| 5. End (not on an S40) | `POST /Endpoints/<app_id>/Disconnect` |

A message holds only what changed, so keep the last value of everything. Every
command goes in an envelope with the client's id and a new GUID.

Modes and targets belong to a schedule, not to a zone. Write to the one in use:

| Schedule | Number |
|----------|--------|
| Manual mode | 16 + zone |
| Away | 24 + zone |
| Hold | 32 + zone |

Keep the cooling target at least 3 F (1.5 C) above the heating target.

## How sure are we?

**Well supported.** Connecting, reading, modes, targets, schedules, holds and
Away. They come from one client that many people use in Home Assistant.

**Maybe.**

- Everything rests on that one client family. There is no second source.
- Restarting the controller is a reset message with a fixed value. It is probably
  only a restart.
- No way to find the thermostat on the network is known.
- Nobody has checked whether the newer M40 and E40 work the same way.
- Installer parameters are numbers that differ by equipment.

Nothing here has been run against a thermostat by this project.

See `device-specs/devices/lennox-icomfort.yaml` for the full spec.

## References

- [PeteRager/lennoxs30api](https://github.com/PeteRager/lennoxs30api)
- [PeteRager/lennoxs30](https://github.com/PeteRager/lennoxs30)
- [Lennox E30 and S30 user guide (PDF)](https://www.lennox.com/literature/Lennox_iComfortS30_Homeowner_Manual.pdf)
- [iComfort S30 installation and setup guide (PDF)](https://www.support.lennoxicomfort.com/help/images/S30-install.pdf)
- [Lennox S40 user guide (PDF)](https://www.lennox.com/dA/a49c502e3f/Lennox%20S40%20Smart%20Thermostat%20User%20Guide.pdf)
