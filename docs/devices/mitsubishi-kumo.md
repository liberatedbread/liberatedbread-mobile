# Mitsubishi Electric kumo cloud Wi-Fi Adapter

> **Status**: Spec Available (unverified)
> **Protocol**: Wi-Fi (HTTP, JSON with a per-request token)
> **Manufacturer**: Mitsubishi Electric (METUS in North America)
> **Manufacturer Status**: Active

## Overview

A plug-in adapter that puts a Mitsubishi mini-split or ducted heat pump on
Wi-Fi. The second generation (PAC-USWHS002-WF-1 and WF-2) takes JSON over plain
HTTP on the LAN. Each request needs a token made from two secrets that belong to
that adapter. They come from the owner's kumo cloud account, once. After that
control is local.

The first generation (PAC-WHS01WF-E) takes XML and has no password.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes (vendor app for Wi-Fi, then save two secrets) |
| Methods | `cloud_account`; `ble_provisioning` (the vendor app's own); `wps` (first generation) |
| Passphrase protection | device_encrypted |
| Confidence | medium |

pykumo's tools fetch the adapter password and crypto serial. At the last check
that route was blocked for US accounts that had not saved them already. A saved
copy keeps working.

Wi-Fi setup over Bluetooth needs a key that only the vendor's cloud hands out,
so a new second-generation adapter cannot be set up offline.

**Factory reset**: press **RESET** on the adapter. On a WF-2, LED 2 turns amber.
On a PAC-WHS01WF-E hold RESET for 15 seconds; 2 seconds only restarts it.
This clears the adapter, not the heat pump.

## Pairing

| Property | Value |
|----------|-------|
| Pairing required | The two secrets, per adapter |
| Security mode | `app_layer` |
| Bonding | `none` |
| One client at a time | Yes, in practice. Leave about 250 ms between requests |
| Confidence | medium |

## Protocol Summary

`PUT /api?m=<token>` on port 80, for reads and writes.

| Body | Meaning |
|------|---------|
| `{"c":{"indoorUnit":{"status":{}}}}` | Read state |
| `{"c":{"indoorUnit":{"status":{"mode":"heat"}}}}` | Set mode: `off`, `heat`, `cool`, `dry`, `vent`, `auto` |
| `{"c":{"indoorUnit":{"status":{"spHeat":21}}}}` | Heating target, °C |
| `{"c":{"indoorUnit":{"status":{"spCool":24.5}}}}` | Cooling target, °C |
| `{"c":{"indoorUnit":{"status":{"fanSpeed":"quiet"}}}}` | Fan |
| `{"c":{"adapter":{"status":{"runState":"reboot"}}}}` | Restart the adapter |

Answers have the same shape under `r`. The token is a SHA-256 over an 88-byte
buffer; the spec gives the layout and a vector.
`tests/test_mitsubishi_kumo_spec.py` checks it.

**Discovery**: broadcast `MEUS-ADAPTER-0` to UDP port 58880. A second-generation
adapter answers with its 16-character serial, a space and its HTTP port. Send
`PAC-WHS01WF-E` for the first generation.

**First generation**: `GET /smart` reads XML. `POST /smart` sends a 22-byte
indoor-unit frame as hex, for example
`fc41013010010100010000000000000000000000007b` for power on.

## How sure are we?

**Well supported.** The second-generation address, token, JSON, modes, targets,
fan and vane. Two open clients and the vendor app's code agree.

**Maybe.**

- Every first-generation command. The frame layout matches the well-known CN105
  serial protocol, but the HTTP wrapping is from app code alone, and one code
  path wraps the XML in JSON.
- UDP discovery is from app code. We have not seen an adapter answer.
- Writing the test-run flag and the room-temperature offset.
- The battery scale of the wireless sensors, and the outdoor temperature's unit.
- How long an injected room temperature stays valid.

Nothing here has been run against an adapter by this project. An earlier note in
this repository called kumo cloud-only. That is wrong for these adapters.

See `device-specs/devices/mitsubishi-kumo.yaml` for the full spec.

## References

- [dlarrick/pykumo](https://github.com/dlarrick/pykumo)
- [sushilks/kumojs](https://github.com/sushilks/kumojs)
- [PAC-USWHS002-WF-2 product page](https://www.mitsubishipro.com/products/PAC-USWHS002-WF-2)
- [PAC-USWHS002-WF-2 installation manual (PDF)](https://cdn.rfwel.com/legwdi/techdocs/PAC-USWHS002-WF-2_Install_Manual.pdf)
- [PAC-WHS01WF-E user manual (PDF)](https://archive.org/download/manualzilla-id-5871065/5871065.pdf)
