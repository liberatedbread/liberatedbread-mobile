# ednet.power gateway (84290)

> **Status**: Identify-only (untested)
> **Protocol**: Wi-Fi/LAN
> **Manufacturer**: ednet
> **Manufacturer Status**: Unsupported

## Overview

A Wi-Fi gateway for ednet.power radio sockets. We can only describe how it joins the network. No local command is known.

## Hardware

| Property | Value |
|---|---|
| Radio | Wi-Fi 2.4 GHz and 433.92 MHz for the sockets |
| Module | Hi-Flying HF-LPB100 |
| MAC prefix | ac:cf:23 (Hi-Flying) |

## Initial Setup

| Property | Value |
|---|---|
| Setup required | Yes |
| Method | `smartconfig` |
| Passphrase protection | unknown |
| Confidence | low |

The guide needs an app account. Whether that service still works is not known.

1. Plug the gateway in and hold its button for more than 5 seconds. The red light blinks fast.
2. In the app open "Master device", tap "+", enter the Wi-Fi password and tap Start. The light turns blue.
3. Wait for the message from protocol_details.join_message.

**Factory reset**: No reset steps were found.

**New phone or network**: Not checked. We expect that new Wi-Fi details can be given without a reset.

## Pairing

Nothing is known about local access.

## Protocol Summary

See `device-specs/devices/ednet-power-gateway.yaml` for every field.

## How sure are we?

Well supported:

- The DHCP name and the broadcast after joining. Every recording shows them.

Maybes:

- The Hi-Flying search on port 48899. It is normal for this module, but was not tried.

Still unknown:

- All commands.
- If the cloud service still works.

## References

No public page about this protocol was found in the research.
