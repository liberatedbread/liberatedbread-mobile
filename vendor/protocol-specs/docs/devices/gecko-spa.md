# Gecko in.touch 2 Spa Controller

> **Status**: Spec Available (messages from an open client in real use; status tables are not included; not run on our hardware)
> **Protocol**: LAN (UDP 10022)
> **Manufacturer**: Gecko Alliance
> **Manufacturer Status**: Active

## Overview

The in.touch 2 kit links a hot tub with a Gecko controller to the home router. One module sits at the spa and one plugs into the router; they talk by radio. Any client on the network can control the spa over UDP with no login. The first in.touch and in.touch 3 are not covered.

The machine-readable spec is [`device-specs/devices/gecko-spa.yaml`](https://github.com/liberatedbread/liberatedbread-protocol-specs/blob/main/device-specs/devices/gecko-spa.yaml).

## How sure are we?

**Well supported.** Discovery, the message wrapper, the keys, the water care mode and the temperature scale. They come from an open client used with real spas. The maker's TechBook confirms the port.

**Maybe.**

- Adding, changing and deleting water care schedules: seen in the vendor app only.
- The one status position given as an example is for one platform and revision.

**Not in this spec.** What each status byte means. It depends on the controller and its revision; use geckolib's tables.

!!! warning "These commands move water and heat it"
    Pumps start at once. Be sure nobody is in the tub.

## Protocol Summary

| Item | Value |
|---|---|
| Find it | UDP broadcast `<HELLO>1</HELLO>` to port 10022 |
| Reply | `<HELLO>spa-id\|name</HELLO>` |
| Wrapper | `<PACKT><SRCCN>client</SRCCN><DESCN>spa</DESCN><DATAS>message</DATAS></PACKT>` |
| Keep alive | `APING` every 2 seconds |
| Press a key | `SPACK`, sequence, platform, `02 39`, key |

| Key | Number |
|---|---|
| Pumps 1 to 5 | 1 to 5 |
| Blower | 6 |
| Light | 16 |
| Up, down | 21, 22 |

Temperatures are tenths of a °F above freezing: °C = raw / 18.

**Traps.** Keys step through states; they do not set one. Answer every `STATP` push, or it comes again. Treat messages as bytes, not as UTF-8 text.

## Initial Setup

Plug the home module into the router with a cable. The two modules are paired at the factory.

**Pair again**: press the pairing button on the home module with a paper clip. The light flashes yellow fast. Switch the spa's breaker off, wait a few seconds, and switch it on.

## References

- [gazoodle/geckolib](https://github.com/gazoodle/geckolib)
- [gazoodle/gecko-home-assistant](https://github.com/gazoodle/gecko-home-assistant)
- [in.touch 2 TechBook (PDF)](https://geckoalliance.com/wp-content/uploads/2023/01/touch2_techbook_en.pdf)
