# Pentair ScreenLogic / ScreenLogic2 Protocol Adapter

> **Status**: Spec Available (from open-source clients; not replayed against hardware)
> **Protocol**: LAN: UDP 1444 discovery, then a binary protocol on TCP (port 80 by default)
> **Manufacturer**: Pentair
> **Manufacturer Status**: Active. The cloud is optional and only used for remote access

## Overview

The ScreenLogic protocol adapter is a small box that connects a Pentair
IntelliTouch, EasyTouch or SunTouch pool and spa controller to the home
network. It is wired to the controller's RS-485 COM port and to the router by
Ethernet. The vendor's ScreenLogic apps do everything through it: water and
air temperatures, circuits (pump, spa, lights, cleaner, features), heat
setpoints and heat modes, the salt chlorinator and the IntelliChem
chemistry controller.

The LAN protocol needs no account, no internet and, in practice, no
password. Two independent open-source clients implement it:
[screenlogicpy](https://github.com/dieselrabbit/screenlogicpy), which Home
Assistant's core `screenlogic` integration uses, and
[node-screenlogic](https://github.com/parnic/node-screenlogic). This spec is
transcribed from them.

IntelliCenter panels are a different product with their own JSON-over-WebSocket
API on the panel itself. They are out of scope here; see
`research-notes/pentair-intellicenter.md`.

> **Safety**: this protocol switches pumps and heaters and sets chlorine and
> chemical dosing with nobody at the equipment. Every circuit, heater,
> chlorinator and chemistry write is flagged `advanced` in the spec, and the
> spec carries a `safety_advisory`. The controller's own flow and freeze
> interlocks are what protect the equipment. Check the pool in person around
> a remote change, and test the water after any chemistry change.
>
> **Security**: there is no credential on the LAN path. Anything that can reach
> the adapter's TCP port can run the pump and the heater. Keep it on a trusted
> segment and never forward the port to the internet.

## Hardware

| Property | Value |
|----------|-------|
| Product | ScreenLogic / ScreenLogic2 protocol adapter (sold in the ScreenLogic interface kits) |
| Controllers | IntelliTouch, EasyTouch (1 and 2), SunTouch / IntelliCom |
| Network | Ethernet, DHCP |
| Bus to the controller | RS-485 (the panel's COM port) |
| MAC OUI | `00:C0:33` (the prefix Home Assistant's DHCP matcher uses) |
| Category | `hub` |
| Aliases | ScreenLogic2 Protocol Adapter, ScreenLogic Interface Kit |
| Companion apps | Pentair ScreenLogic (mobile and desktop) |

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes, but only installation wiring |
| Method | `wired` |
| Setup AP / advertised name | None. Discovery replies name it `Pentair: XX-XX-XX` (the last three MAC bytes) |
| Passphrase protection | not_applicable (Ethernet, no Wi-Fi credentials) |
| Confidence | medium (two open-source clients) |

Wire the adapter to the controller's COM port and to the router, as Pentair's
installation guide describes. It takes a DHCP address and answers the UDP
discovery broadcast. Nothing else is needed for local control.

**Factory reset**: not documented for the adapter by any source read for this
spec. What a client depends on (circuits, schedules, setpoints, temperature
unit) lives in the controller, not the adapter.

**Rebinding to a new network**: plug it into the new router. It is a wired
DHCP client, so rediscover it with the broadcast because the address may
change.

## Pairing

| Property | Value |
|----------|-------|
| Pairing required | No |
| Security mode | `none` |
| Bonding | `none` |
| One client at a time | No (the vendor app and an integration run side by side); the limit is unknown |
| Confidence | medium |

The session opens with a challenge and a login, but on the LAN the login's
password field is not checked. screenlogicpy sends a dummy value,
node-screenlogic sends sixteen zero bytes, and Home Assistant's setup asks
only for an address and port. The remote-access password set in the vendor
app is used only on the vendor's internet dispatcher path.

**Recovery**: heavy parallel clients are reported to wedge the adapter. Close
extra clients and reconnect, or power-cycle the adapter.

## Protocol Summary

### Discovery

Broadcast the eight bytes `01 00 00 00 00 00 00 00` to UDP
`255.255.255.255:1444`. Each adapter answers with 40 bytes:

| Offset | Length | Field |
|--------|--------|-------|
| 0 | 4 | u32 LE check value, always 2 on a valid reply |
| 4 | 4 | IPv4 address, first octet first |
| 8 | 2 | u16 LE TCP port (80 by default) |
| 10 | 1 | gateway type |
| 11 | 1 | gateway subtype |
| 12 | 28 | gateway name, null-padded ASCII, `Pentair: XX-XX-XX` |

A synthetic reply for an adapter at `192.168.1.50:80`:

```text
02 00 00 00 c0 a8 01 32 50 00 02 02 50 65 6e 74 61 69 72 3a
20 44 44 2d 45 45 2d 46 46 00 00 00 00 00 00 00 00 00 00 00
```

The broadcast does not cross VLANs. On a segmented network, connect to a
known address instead.

### Connecting and logging in

1. Open TCP to the address and port from the discovery reply.
2. Send the ASCII connect string `CONNECTSERVERHOST\r\n\r\n` with no header.
   Nothing comes back for it.
3. Send a challenge (code 14). The reply (code 15) carries the adapter's MAC
   address as a string, for example `00-C0-33-XX-XX-XX`. That is the stable
   identity.
4. Send the login (code 27): schema 348, connection type 0, a client-version
   string, a 16-byte password array (zeros), process id 2. The reply is code
   28. Code 13 means the login was rejected.

### Framing

Every message after the connect string, in both directions, is an 8-byte
little-endian header and a payload:

| Offset | Length | Field |
|--------|--------|-------|
| 0 | 2 | message id (client-chosen, echoed; pushes use 32767 and up) |
| 2 | 2 | message code (a reply is the request code + 1) |
| 4 | 4 | payload length, header not counted |

TCP splits and joins messages, so buffer until you have 8 + payload length
bytes. Strings in payloads are a u32 length (high bit set means UTF-16), the
bytes, then zero padding to a multiple of four. Integers are little-endian,
except in the IntelliChem reply, which is mostly big-endian.

### Commands

| Code | Request payload | What it does |
|------|-----------------|--------------|
| 12526 | u32 0 | Pool status: air and water temperatures, setpoints, heat modes, circuit states, summary chemistry |
| 12532 | u32 0, u32 0 | Controller configuration: setpoint limits, °C/°F, model, equipment flags, circuit names and functions |
| 12572 | u32 0 | Salt chlorinator configuration |
| 12584 | u32 0, u32 pump index | One pump's type, state, watts, rpm, gpm |
| 12592 | u32 0 | IntelliChem chemistry |
| 12530 | u32 0, u32 circuit id, u32 0/1 | Circuit off/on **(advanced)** |
| 12528 | u32 0, u32 body, u32 temperature | Heat setpoint **(advanced)** |
| 12538 | u32 0, u32 body, u32 mode | Heat mode: 0 off, 1 solar, 2 solar preferred, 3 heater, 4 don't change **(advanced)** |
| 12538 | u32 0, u32 body, u32 0 | Heat off for the pool or spa (`pool_heat_off`, `spa_heat_off`), a fixed frame and not advanced |
| 12576 | u32 0, pool %, spa %, super chlorinate, hours | Chlorinator output **(advanced)** |
| 12594 | u32 0, pH x100, ORP, calcium, alkalinity, CYA, salt | IntelliChem setpoints **(advanced)** |
| 12556 | u32 0, u32 command | Colour-light show |
| 12522 / 12524 | u32 0, u32 client id | Subscribe to / unsubscribe from pushes |
| 16 | none | Ping |

A set command is acknowledged by its code + 1 with an empty payload. Code 30
(invalid request) or 31 (bad parameter) means it was refused. Body 0 is the
pool, body 1 the spa. Temperatures are whole degrees in the panel's unit,
which the controller configuration reports. Circuits are addressed by the id
the panel reports (500 and up on the documented systems, for example spa 500
and pool 505). Read them from the configuration rather than hard-coding them.

As an example, turning circuit 505 on with message id 0:

```text
00 00 f2 30 0c 00 00 00 00 00 00 00 f9 01 00 00 01 00 00 00
```

### Push updates

After an add-client request, the adapter sends status (12500), chemistry
(12505) and light-colour (12504) messages unsolicited on the same socket.
screenlogicpy pings every 300 s to keep the subscription alive.

### Control entities

The spec declares read-only sensors (temperatures, setpoints, heat modes,
salt, chlorinator output, pH, ORP, pump power and speed) and no control
entities. Every equipment write is `advanced`, and the repository's rule is
that a one-tap control is never bound to an advanced command. A client that
offers these controls builds them itself, behind the safety advisory. Circuit
states sit at a variable offset in the status reply, so reading one means
walking the circuit list.

See `device-specs/devices/pentair-screenlogic.yaml` for the full
machine-readable spec, and `tests/test_pentair_screenlogic_spec.py` for the
vectors.

## Tools Used

- [x] Source reading of screenlogicpy and node-screenlogic (including
      screenlogicpy's annotated frame dumps)
- [ ] No hardware capture by this project

## References

- <https://github.com/dieselrabbit/screenlogicpy>
- <https://github.com/parnic/node-screenlogic>
- <https://www.home-assistant.io/integrations/screenlogic>
- <https://www.troublefreepool.com/threads/pentair-screenlogic-protocol-adapter-issues.213164/>
