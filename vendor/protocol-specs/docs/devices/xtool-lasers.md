# xTool laser cutters

> **Status**: Spec Available (untested)
> **Protocol**: Wi-Fi (HTTP, WebSocket, UDP search)
> **Manufacturer**: Makeblock (xTool)
> **Manufacturer Status**: Active

## Overview

Laser cutters and engravers with local control. No account or password is needed, so anyone on the network can control them.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes |
| Method | `wired` |
| Confidence | low (not tried here) |

The vendor's program puts the machine on your Wi-Fi. After that everything is local.

## Pairing

None. The machine accepts any client on the network.

## Protocol Summary

| Models | Interface |
|---|---|
| S1 | WebSocket 8081, text codes such as `M222`; `POST /cmd` on HTTP 8080 |
| D1, D1 Pro | HTTP 8080, such as `/progress` and `/cnc/data?action=stop` |
| F, P2, P3, M1 Ultra, older firmware | HTTP 8080, such as `/device/runningStatus` and `/processing/pause` |
| M1, P1, older firmware | HTTP 8080, such as `/cnc/status` and `/cnc/data?action=pause` |
| F, M, P models, newer firmware | `wss` on port 28900 with framed JSON |

To find machines, broadcast `{"ip":…,"port":…,"requestId":1}` to UDP port 20000. Newer firmware
wants an encrypted multicast search, described in the spec.

## How sure are we?

- **Good:** The S1 commands. They were measured on a real machine.
- **Maybe:** Everything but the S1 was read from the vendor's program and not tried.
- **Maybe:** The open client uses GET for pause and stop on the F, P2, P3 and M1 Ultra models. Its author did not test them.
- **Not known:** Which firmware of the M1 and P2 switches to the newer interface.
- **Not known:** The hotspot names of models other than the P2.
- **Not known:** Factory reset.

See `device-specs/devices/xtool-lasers.yaml` for the full spec.
