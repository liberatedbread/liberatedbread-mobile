# Mertik Maxitrol Wi-Fi Fireplace Modules

> **Status**: Spec Available (untested)
> **Protocol**: Wi-Fi
> **Manufacturer**: Mertik Maxitrol
> **Manufacturer Status**: Active

## Overview

Wi-Fi modules inside gas fires sold as Valor, Gazco, Bellfires and others. They obey simple text frames on the home network with no password.

!!! warning "Safety"
    These commands light a gas fire, and anyone on the network can send them. Only light it when somebody is in the room and nothing is in front of the glass. Keep the module off guest networks. Keep the handset and the gas valve within reach.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes |
| Method | `cloud_account` |
| Confidence | medium (not tried by this project) |

The MyFire, Valor or Gazco app puts the module on Wi-Fi. No local way to do that was written down. Control afterwards is fully local.

1. Add the fire in the maker's app.

## Pairing

None.

## Protocol Summary

TCP port 2000, no password. A frame is `02`, text, `03`. The text is `3030303080`, a command and a value.

The fire must be lit with `1A` first; the burner level works after that.

| Command | Sent | What it does |
|---|---|---|
| `get_status` | `02 33 30 33 30 33 30 33 30 38 30 30 33 03` | Ask for the status. |
| `get_info` | `02 33 30 33 30 33 30 33 30 38 30 30 31 03` | Ask for device details. |
| `ignite` | `02 33 30 33 30 33 30 33 30 38 30 31 41 03` | Light the pilot and burner. **Advanced.** |
| `fire_off` | `02 33 30 33 30 33 30 33 30 38 30 31 30 03` | Everything off, pilot too. |
| `standby` | `02 33 30 33 30 33 30 33 30 38 30 31 36 30 30 03` | Burner off, pilot stays lit. |
| `flame_low` | `02 33 30 33 30 33 30 33 30 38 30 31 36 38 30 03` | Lowest flame. **Advanced.** |
| `flame_medium` | `02 33 30 33 30 33 30 33 30 38 30 31 36 43 30 03` | Middle flame. **Advanced.** |
| `flame_high` | `02 33 30 33 30 33 30 33 30 38 30 31 36 46 46 03` | Highest flame. **Advanced.** |
| `aux_on` | `02 33 30 33 30 33 30 33 30 38 30 32 30 30 31 03 0a` | Second burner on. **Advanced.** |
| `aux_off` | `02 33 30 33 30 33 30 33 30 38 30 32 30 30 30 03 0a` | Second burner off. |
| `light_on` | `02 33 30 33 30 33 30 33 30 38 30 33 30 30 31 03` | Light on. |
| `light_off` | `02 33 30 33 30 33 30 33 30 38 30 33 30 30 30 03` | Light off. |
| `manual_mode` | `02 33 30 33 30 33 30 33 30 38 30 42 30 03` | Manual mode. |
| `eco_mode` | `02 33 30 33 30 33 30 33 30 38 30 42 33 30 31 03` | Eco mode. **Advanced.** |
| `thermostat_mode` | `02 33 30 33 30 33 30 33 30 38 30 42 32 30 31 03` | Thermostat mode. The fire then lights and dims by itself. **Advanced.** |
| `target_18` | `02 33 30 33 30 33 30 33 30 38 30 42 32 46 44 30 30 42 34 03` | Thermostat target 18 °C. **Advanced.** |
| `target_20` | `02 33 30 33 30 33 30 33 30 38 30 42 32 46 44 30 30 43 38 03` | Thermostat target 20 °C. **Advanced.** |
| `target_22` | `02 33 30 33 30 33 30 33 30 38 30 42 32 46 44 30 30 44 43 03` | Thermostat target 22 °C. **Advanced.** |

## How sure are we?

Good. Several projects measured real fires and mostly agree. Most facts about a burning fire rest on one or two fires.

Not known yet:

- What the remaining flag characters mean.
- How to put a module on Wi-Fi without the app.
- Whether all brands obey the second-burner and light commands.

See `device-specs/devices/mertik-maxitrol-fireplace.yaml` for the full spec.
