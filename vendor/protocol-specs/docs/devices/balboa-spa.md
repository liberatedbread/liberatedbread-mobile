# Balboa bwa Wi-Fi Spa Module

> **Status**: Spec Available (two open clients and the vendor app agree; not run on our hardware)
> **Protocol**: Wi-Fi (TCP 4257, UDP 30303)
> **Manufacturer**: Balboa Water Group
> **Manufacturer Status**: Active

## Overview

The bwa Wi-Fi Module 50350 puts many brands of hot tub with a Balboa BP controller on the network. It talks to any client on the LAN with no login and no cloud. ControlMySpa gateways are a different product and are not covered.

The machine-readable spec is [`device-specs/devices/balboa-spa.yaml`](https://github.com/liberatedbread/liberatedbread-protocol-specs/blob/main/device-specs/devices/balboa-spa.yaml).

## How sure are we?

**Well supported.** Discovery, framing, status and the pump, blower and light buttons. Two open clients and the vendor app agree.

**Maybe.**

- Heating mode "ready in rest" is 2 in the clients and 3 in the written notes.
- Clear reminder, soak and end-priming codes are in the open clients but not in the vendor app's list.
- The bit order of pumps 5 to 8 in the configuration reply comes from one client.
- Temperatures in fault records may use another scale.

!!! warning "These commands move water and heat it"
    Pumps and heating start at once. Be sure nobody is in the tub.

## Protocol Summary

| Item | Value |
|---|---|
| Find it | UDP broadcast to port 30303, text `Discovery: Who is out there?` |
| Reply | Name starting `BWGS`, then the MAC (starts `00:15:27`) |
| Control | TCP 4257, no login |
| Frame | `7E`, length, 3 type bytes, payload, CRC, `7E` |
| CRC | CRC-8, polynomial 07, start 02, final XOR 02 |

| Action | Frame |
|---|---|
| Identify | `7e 05 0a bf 04 77 7e` |
| Pump 1 next step | `7e 07 0a bf 11 04 00 85 7e` |
| Light 1 next step | `7e 07 0a bf 11 11 00 93 7e` |
| Set 100 °F | `7e 06 0a bf 20 64 29 7e` |

**Traps.** Buttons step through states; they do not set one. Read the status after each press. Temperatures are whole °F or half °C, depending on a flag in the same message.

## Initial Setup

The module makes its own network, `BWGSpa_` and six characters. The Wi-Fi settings message sends the home passphrase in the clear.

**Factory reset**: hold a magnet on the right side of the module for about 10 seconds.

## References

- [garbled1/pybalboa](https://github.com/garbled1/pybalboa)
- [ccutrer/balboa_worldwide_app](https://github.com/ccutrer/balboa_worldwide_app)
- [Home Assistant: Balboa](https://www.home-assistant.io/integrations/balboa/)
