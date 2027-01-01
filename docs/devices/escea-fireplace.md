# Escea Network Gas Fireplace

> **Status**: Spec Available (untested)
> **Protocol**: UDP port 3300 on the home network
> **Manufacturer**: Escea

## Overview

Gas fireplaces with a wired Ethernet port and a white remote. They answer
short UDP messages with no password. Escea gave the message list to
integrators.

**These commands light a real gas fire.** Ask the user before you send
`power_on`, and do not light a fire in an empty house.

## Initial Setup

Plug the fire into a LAN port on the router. Broadcast the search message to
port 3300. The fire answers with its serial number and PIN. The vendor app
compares the PIN with what the user typed. The fire does not check it.

## Messages

Every message is 15 bytes: `47`, ID, data size, ten data bytes, checksum,
`46`. The checksum is the sum of bytes 1 to 12, mod 256.

| Command | ID | Reply |
|---------|----|-------|
| Search | `50` | `90`: serial, PIN |
| Status | `31` | `80` |
| On / off | `39` / `3A` | `8D` / `8F` |
| Fan boost on / off | `37` / `38` | `89` / `8B` |
| Flame effect on / off | `56` / `55` | `61` / `60` |
| Set temperature (4 to 30 °C) | `57` | `66` |

The status reply has six data bytes: new timers, fire on, fan boost, flame
effect, wanted temperature, room temperature. Temperatures are whole °C.

## How sure are we?

**Well supported.** The messages come from the vendor's document. Its example
passes the checksum, and the older app uses the same port and size.

**Maybe.** Third-generation fires (black remote, Bluetooth and Wi-Fi) are
reported to answer on port 3300 too. Their Bluetooth messages are not known.

Nobody on this project has run this against a fireplace.

## References

- [Home Assistant Escea integration](https://www.home-assistant.io/integrations/escea/)
- [Fireplace LAN protocol v0.3](https://github.com/snikch/escea/files/644165/630260_3.Escea.Fireplace.LAN.Comms.Spec.pdf)
- [Escea network summary](https://raw.githubusercontent.com/lazdavila/pescea/master/Escea_Controller_Network_Communications_Summary.pdf)

See `device-specs/devices/escea-fireplace.yaml` for the full spec.
