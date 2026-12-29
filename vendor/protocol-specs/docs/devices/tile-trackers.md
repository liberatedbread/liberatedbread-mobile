# Tile Bluetooth Trackers

> **Status**: Spec Available (untested). Needs each Tile's key from the old account
> **Protocol**: BLE
> **Manufacturer**: Tile (Life360)
> **Manufacturer Status**: Active, but the Tile app is being closed

## Overview

Life360 is closing the Tile app and moving owners to its own app, which may not take
every older Tile. Ringing a Tile needs neither. It is a short signed exchange over
Bluetooth, and Home Assistant already does it.

The facts come from two open clients, [node-tile](https://github.com/lesleyxyz/node-tile)
and [python-tile-ble](https://github.com/joostlek/python-tile-ble). This project has not
tried them on a Tile.

Machine-readable spec: `device-specs/devices/tile-trackers.yaml`. Where this page and the
spec disagree, the spec wins.

!!! warning "Save the keys while your account works"
    Each Tile has a key that only the Tile cloud hands out. Fetch it once, for example
    with Home Assistant's
    [Tile BLE integration](https://www.home-assistant.io/integrations/tile_ble/). Without
    it a Tile can still be seen nearby, but not rung.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes: an activated Tile and its key |
| Method | `ble_direct` |
| Advertised service | `0000feed-0000-1000-8000-00805f9b34fb` |
| Passphrase protection | not_applicable (no network) |
| Confidence | medium (public source; not replayed) |

A Tile that nobody has activated advertises
`0000feec-0000-1000-8000-00805f9b34fb` instead. How to activate one without the app is not
known.

## Pairing

| Property | Value |
|----------|-------|
| Pairing required | Yes |
| Security mode | `app_layer`: HMAC-SHA256 with the Tile's 16-byte key |
| Bonding | `none` |
| One central at a time | Yes |

## Protocol Summary

| Characteristic | Use |
|----------------|-----|
| `9d410018-35d6-f4dd-ba60-e7bd8dc491c0` | Requests |
| `9d410019-35d6-f4dd-ba60-e7bd8dc491c0` | Answers |
| `9d410007-35d6-f4dd-ba60-e7bd8dc491c0` | Tile ID, on newer Tiles |

1. Send `authenticate` with 14 random bytes. The answer proves that the Tile has the key.
2. Send `open_channel` with the same bytes. The answer gives a channel number and 13
   bytes, and both sides work out a session key.
3. Send `ready`. If the key is wrong, the Tile closes the channel here.
4. Send `ring` with volume 1 to 3.

Every message on the channel carries a counter-based 4-byte signature. The spec has the
formula and test vectors.

**Telling Tiles apart**: older Tiles use the first six bytes of their Tile ID as their
Bluetooth address. Newer ones set the two highest bits of the first byte.

## Known problems

Tiles with firmware 48.x are said to refuse the subscription under Linux.

## References

- [Tile BLE in Home Assistant](https://www.home-assistant.io/integrations/tile_ble/)
- [python-tile-ble](https://github.com/joostlek/python-tile-ble)
- [node-tile](https://github.com/lesleyxyz/node-tile)
