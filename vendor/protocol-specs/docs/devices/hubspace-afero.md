# Hubspace (Afero) fans, lights and plugs

> **Status**: Identify-only (untested)
> **Protocol**: UART inside the device; cloud; BLE for setup
> **Manufacturer**: Afero (radio and cloud); sold by The Home Depot
> **Manufacturer Status**: Active

## Overview

Home Depot's Hubspace fans, lights and plugs hold an Afero radio module. The app goes through Afero's cloud, and no local network API was found. The one known local way in is the serial line between the module and the main board: take the module out and put your own chip in its place.

**These are mains devices. Switch off the breaker before you open one.**

The machine-readable spec is `device-specs/devices/hubspace-afero.yaml`.

## Hardware

| Property | Value |
|----------|-------|
| Recorded product | Tager 52 in. ceiling fan |
| Serial | 9600 baud, 8N1, probably 3.3 V |
| Bluetooth | Company number `0xd202`. Setup only. Not decoded |

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | `wired` |
| Passphrase protection | `not_applicable` |
| Confidence | Low |

With the mains off, take the Afero module out of the board and connect your own 3.3 V serial device in its place. esphome-afero uses an ESP32 and has not finished this work.

**Factory reset:** No reset steps were found in our notes.

**Rebinding:** The serial wires do not depend on a network.

## Pairing

| Property | Value |
|----------|-------|
| Pairing required | No |
| Security mode | `none` |
| Bonding | none |
| Confidence | low |

This is about the serial wires. The Bluetooth link has its own security, not worked out.

## Protocol Summary

**The fan.** Every message starts with `20` and ends with an XOR of the bytes before it.

| Message | Meaning |
|---------|---------|
| `20 01 00 00 21` | Ask for the state |
| `20 01 00 08 14 00 00 00 00 00 00 3d` | Answer: 20 percent, blowing down |
| `20 01 00 08 64 00 00 00 00 00 80 cd` | Answer: 100 percent, blowing up |
| `20 02 00 00 22` | Off |
| `20 02 64 00 46` | 100 percent |

The byte after the header is the speed in percent. The nine speeds are 20, 30 and so on to 100.

**afPro.** Afero published another serial protocol for its module. The fan does not use it. Other products might. The spec has a full summary.

## How sure are we?

Nothing here was run on our own hardware.

**Well supported**

- The fan's bytes. All 38 recorded messages decode cleanly and have a right check byte. We did that decoding: the project that made them only has timings.
- The status request. It worked from the project's own chip.
- afPro, from Afero's own guide.

**Maybe**

- Speed commands from another chip. The project had not got them to work yet.
- Which products use afPro.
- Pins and voltage.

**Not known**

- Whether the fan board obeys set_speed from another chip.
- The message that sets the direction, and the one for the fan's light.
- Which pins carry the signals, and their voltage.
- Which Hubspace products use afPro.
- Everything after connecting over Bluetooth.

## References

- [esphome-afero](https://github.com/dresslerc/esphome-afero)
- [Afero developer guide](https://github.com/aferodeveloper/afero-devdocs)
- [Afero UART note](https://raw.githubusercontent.com/aferodeveloper/afero-devdocs/main/docs/files/TechNote-AferoUARTProtocol.pdf)
- [DHSK-AF20 filing](https://fccid.co/fcc/2AGLL-2EGEN2)
