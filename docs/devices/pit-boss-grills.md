# Pit Boss Smart Pellet Grills

> **Status**: Identify-only, source-derived, untested
> **Protocol**: BLE GATT (JSON requests), HTTP on some boards
> **Manufacturer**: Dansons (active)

## Overview

Pit Boss and Louisiana pellet grills with a connected control board. A local client can read temperatures and faults, set targets, switch the light, and shut down without an account.

The spec is identify-only because requests are JSON sent in pieces. The details a client needs are all there.

The machine-readable spec is [`pit-boss-grills.yaml`](https://github.com/liberatedbread/liberatedbread-protocol-specs/blob/main/device-specs/devices/pit-boss-grills.yaml).

## Initial setup and pairing

| Property | Value |
|---|---|
| Setup required | No for Bluetooth |
| Found by | Name starting with the board, such as `PBL-` or `PBV2-` |
| Pairing | None. The owner can set a grill password |

**Factory reset**: not known.

## Safety

Turning on lights a fire. Feeding pellets runs the auger. Do neither unless someone is at
the grill and has followed the manual's start-up steps.

## Sending a request

1. Subscribe to `306d4f53-5f44-4247-5f6c-6f675f5f5f30` (log) and
   `5f6d4f53-5f52-5043-5f72-785f63746c5f` (answer length).
2. Write the length of the JSON, 4 bytes, high byte first, to
   `5f6d4f53-5f52-5043-5f74-785f63746c5f`.
3. Write the JSON to `5f6d4f53-5f52-5043-5f64-6174615f5f5f`, 20 bytes at a time.
4. When the answer length arrives, read the same characteristic until you have it all.

`{"id": 1, "method": "PB.GetState", "params": {}}` returns status and temperatures.

## Commands

Send these with `PB.SendMCUCommand` as `params.command`.

| Hex | Action |
|---|---|
| `fe0201ff` / `fe0200ff` | Light on / off (`fe0202ff` off on PBL and PBP boards) |
| `fe0901ff` / `fe0902ff` | °F / °C |
| `fe0501 020205 ff` | Target 225 |
| `fe0102ff` | Shut down |
| `fe0101ff` | Light the grill. Tried on two models only |

## Reading temperatures

Status (`FE0B`) and temperatures (`FE0C`) are hex text. A temperature is three bytes of one
decimal digit each. 960 means no probe. Positions depend on the board. For PBC, PBG, PBL,
PBP and PBV boards the `FE0C` frame has:

| Byte | Meaning |
|---|---|
| 5, 8, 11, 14 | Probes 1 to 4 |
| 20 | Grill target |
| 23 | Grill temperature |
| 26 | 1 for °F |

The spec has the positions for every board.

## How sure are we?

**Well supported**: sending requests, the light, targets and shut-down, and reading a PBL board.

**Maybe**:

- Turning on. The vendor's tables do not have it. Two models are reported to accept it.
- Positions on boards other than PBL. They come from the vendor's tables, and nobody has confirmed them on hardware.
- Requests over HTTP. Many boards have no HTTP server.
- Targets in °C. Boards differ on whether they want °F.

## References

- [pytboss](https://github.com/dknowles2/pytboss)
- [ha-pitboss](https://github.com/dknowles2/ha-pitboss)
