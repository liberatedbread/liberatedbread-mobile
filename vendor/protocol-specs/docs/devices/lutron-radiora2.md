# Lutron RadioRA 2 Main Repeater

> **Status**: Spec Available (untested)
> **Protocol**: LAN
> **Manufacturer**: Lutron
> **Manufacturer Status**: Active

## Overview

The main repeater of a RadioRA 2 lighting system. It takes plain text commands over Telnet, which Lutron documents.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes |
| Method | `wired` |
| Confidence | medium (not tried by this project) |

The repeater plugs into the router. The installer sets the logins in the RadioRA 2 software.

1. Connect the repeater with a network cable.
2. Create a Telnet login in the RadioRA 2 software and send the project to the repeater.
3. Open TCP port 23, answer the login and password prompts, and send a request.

## Pairing

None.

## Protocol Summary

To find a repeater, send the text `<LUTRON=1>` to the multicast address 224.0.37.42, UDP port 2647. The answer starts with `<LUTRON=2>` and lists the address, the product family `RadioRA2` and the Telnet port.

Telnet on TCP port 23 with a login. Lines start with `#` to set, `?` to ask and `~` for reports. Example: `#OUTPUT,3,1,75,00:01` fades load 3 to 75% in one second and the repeater answers `~OUTPUT,3,1,75.00`.

| Command | Sent | What it does |
|---|---|---|
| `get_level` | `?OUTPUT,{id},1` | Ask for the level of one load. |
| `set_level` | `#OUTPUT,{id},1,{level},00:01` | Set a load to a level. |
| `raise` | `#OUTPUT,{id},2` | Start raising. |
| `lower` | `#OUTPUT,{id},3` | Start lowering. |
| `stop` | `#OUTPUT,{id},4` | Stop raising or lowering. |
| `press_button` | `#DEVICE,1,{button},3` | Press a main repeater button, which runs a scene. |
| `get_occupancy` | `?GROUP,{id},3` | Ask a sensor group. |
| `watch_zones` | `#MONITORING,5,1` | Report load changes. |
| `watch_buttons` | `#MONITORING,3,1` | Report button presses. |
| `watch_occupancy` | `#MONITORING,6,1` | Report occupancy. |

## How sure are we?

Very sure of the commands: they are in Lutron's own document. IDs belong to each house.

From software version 13.0 on there is no default Telnet login. The installer must make one.

Not known yet:

- The messages of the programming software.

See `device-specs/devices/lutron-radiora2.yaml` for the full spec.
