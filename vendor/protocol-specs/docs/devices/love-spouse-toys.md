# Love Spouse and MuSE Toys

> **Status**: Spec Available (untested)
> **Protocol**: BLE
> **Manufacturer**: Various (Love Spouse app)
> **Manufacturer Status**: Active

## Overview

Low-cost toys sold under many brands and run by the Love Spouse app. Most never connect: the phone advertises a coded message and every toy in range obeys it. Some newer ones use a normal Bluetooth connection.

!!! warning "Safety"
    These commands start motors in a toy worn on or in the body. Broadcast commands have no address. Every toy of this kind in range starts, including a stranger's. Do not send them where other people may have one. Only use them with the consent of the wearer, start low, and keep stop within reach. What the toy does when the link drops was not established.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | `ble_direct` |
| Confidence | medium (not tried by this project) |

Broadcast toys need only power. Connecting toys: scan and connect.

1. Switch the toy on.
2. Broadcast toys: advertise a stop frame for about a second and check nothing else reacts.

## Pairing

No Bluetooth pairing was found in the sources.

## Protocol Summary

**Broadcast toys.** Advertise service `ae8f` and manufacturer data for company `00ff`: the head `6db643ce97fe427c` and one tail.

| Action | Tail |
|---|---|
| stop | `e5157d` |
| low | `e49c6c` |
| medium | `e7075e` |
| high | `e68e4f` |
| mode 4 | `e1313b` |
| mode 5 | `e0b82a` |
| mode 6 | `e32318` |
| mode 7 | `e2aa09` |
| mode 8 | `ed5df1` |
| mode 9 | `ecd4e0` |
| hand control level 1 | `f41d7c` |
| hand control level 2 | `f7864e` |
| hand control level 3 | `f60f5f` |
| hand control level 4 | `f1b02b` |
| hand control level 5 | `f0393a` |
| hand control level 6 | `f3a208` |
| hand control level 7 | `f22b19` |
| hand control level 8 | `fddce1` |
| hand control level 9 | `fc55f0` |
| hand control level 10 | `c5175c` |

The YAML has the tails for two- and three-motor toys and the way to compute others.

**Connecting toys** use the services below.

| Service | Characteristic | Use |
|---|---|---|
| `8ac0` | `8ac1` | Control |
| `aaa0` | `aaa1` | Control |
| `aaa0` | `aaa3` | Motion |
| `aaa0` | `aaa4` | Pelvic floor trainer reading |
| `f6c0` | `f6c2` | Control |
| `f6c0` | `f6c1` | Replies |

| Command | Sent | What it does |
|---|---|---|
| `stop` | `aa 01 00 00` | Stop the first motor. |
| `stop_second` | `aa 05 00 00` | Stop the second motor. |
| `stop_third` | `aa 09 00 00` | Stop the extra output of XY-2502. |
| `get_battery` | `aa 00` | Ask for the battery. |
| `run_mode` | `aa 01 <mode> <strength>` | Run a mode. **Advanced.** |
| `strength` | `<level> 01` | Run at a strength. **Advanced.** |
| `mode` | `<mode> 00` | Run a built-in mode. **Advanced.** |
| `stop` | `00 00` | Stop. |

## How sure are we?

Good for the broadcast frames: computed from the app's method and equal to what open projects publish. The connecting toys are from the app only.

Not known yet:

- Which products use which kind.
- Mode numbers of the WB toys.
- What the longer motion frames do in full.

See `device-specs/devices/love-spouse-toys.yaml` for the full spec.
