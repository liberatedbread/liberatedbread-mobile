# AwoX SmartLIGHT mesh / EGLO connect lights, plugs and remotes

> **Status**: Identify-only (untested)
> **Protocol**: BLE (Telink mesh, encrypted)
> **Manufacturer**: AwoX / EGLO
> **Manufacturer Status**: Active

## Overview

AwoX SmartLIGHT and EGLO connect lights, plugs, remotes and a motion sensor. A phone connects to one light, and that light passes commands to the rest. No hub is needed.

The mesh has a name, a password and a long-term key. The vendor cloud makes them. A new client needs those values, or must reset each light and give it new ones.

The machine-readable spec is `device-specs/devices/awox-eglo-connect.yaml`.

## Hardware

| Property | Value |
|----------|-------|
| Name | The mesh name, or `unpaired` on a light nobody has set up |
| Company number | `0x0160` (AwoX) |
| Service | `00010203-0405-0607-0809-0a0b0c0d1910` |
| Newer models | Product numbers from `2000` hex also speak Zigbee and use other commands |

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes |
| Method | `cloud_account` |
| Passphrase protection | `not_applicable` |
| Confidence | Medium |

**Use the mesh values of an existing AwoX home**

The mesh name, password and long-term key are stored in the owner's AwoX account and in the phone that is signed in. The open Home Assistant integration fetches them with the owner's login.

1. Get the mesh name and password from your own AwoX account.
2. Connect to any light whose Bluetooth name is the mesh name and log in.

**Take over a reset light without an account**

Log in with the factory values unpaired and 1234, then write a new name, password and key. The app does this with the cloud's values; the light takes any.

1. Reset the light. It is called unpaired.
2. Log in with unpaired and 1234. Then follow protocol_details.set_network. The read gives 07.

**Factory reset:** Switch a bulb on and off in a set rhythm, or send the mesh command reset_node to a node a client can reach. The light leaves the mesh. Its name is unpaired again.

Bulb: three short and two long switch-ons (source: AwoX mesh bulb user guide 2.1, section 7.5.1):

1. If you can, set the bulb to white. Then switch it off at the wall.
2. Switch it on for 1 second and off for 6 seconds. Do this 3 times.
3. Switch it on for 12 seconds and off for 6 seconds. Do this 2 times.
4. Switch it on. The bulb flashes green, then turns red.

Remote: on and color cycle (source: AwoX mesh bulb user guide 2.1, section 7.5.2):

1. Hold ON and COLOR CYCLE on the remote together for 4 seconds. The remote's light flashes.

Send reset_node (source: AwoX Smart Control 7.1.9, and python-awox-mesh-light):

1. Log in to the mesh and send reset_node to the light's address. The light advertises the name unpaired.

**Rebinding:** No Wi-Fi is involved. A client with the mesh values can always log in.

## Pairing

| Property | Value |
|----------|-------|
| Pairing required | Yes |
| Security mode | `app_layer` |
| Bonding | none |
| Confidence | medium |

There is no Bluetooth pairing. The login proves the mesh name and password and makes a key for the session.

## Protocol Summary

Log in with the mesh name and password. Every packet is then encrypted with a session key. The steps are in the spec, with a test. They are the same as in [GE Cync](ge-cync-ble-mesh.md), apart from AwoX's own command numbers.

The messages below are before encryption. They cannot be written as they are.

| Command | Message | What it does |
|---------|---------|--------------|
| `power_on` | `{node_address} d0 60 01 01` | Switch on. |
| `power_off` | `{node_address} d0 60 01 00` | Switch off. |
| `set_white_brightness` | `{node_address} f1 60 01 {level}` | White brightness. |
| `set_white_temperature` | `{node_address} f0 60 01 {temperature}` | White temperature. 0 is the coolest and 127 the warmest, as the open client uses it. |
| `set_color` | `{node_address} e2 60 01 04 {red} {green} {blue}` | Color. The light goes to color mode. |
| `set_color_brightness` | `{node_address} f2 60 01 {level}` | Brightness in color mode. |
| `set_mode_white` | `{node_address} 33 60 01 00` | Go to white mode. |
| `set_mode_color` | `{node_address} 33 60 01 01` | Go to color mode. |
| `color_sequence` | `{node_address} c8 60 01 {preset}` | Run a color sequence. |
| `candle_mode` | `{node_address} c9 60 01 00` | Flicker like a candle. |
| `store_scene` | `{node_address} ff 60 01 {scene}` | Save the present look as a scene. **Advanced.** |
| `load_scene` | `{node_address} ef 60 01 {scene}` | Show a saved scene. |
| `get_status` | `{node_address} da 60 01 10` | Ask for the state. The answer is a db packet. |
| `get_groups` | `{node_address} dd 60 01 10 01` | Ask for the groups. The answer is a d4 packet with 8 group numbers; ff is an empty place. |
| `group_add` | `{node_address} d7 60 01 01 {group} 80` | Put the node in a group. **Advanced.** |
| `group_remove` | `{node_address} d7 60 01 00 {group} 80` | Take the node out of a group. **Advanced.** |
| `set_node_address` | `{node_address} e0 60 01 {new_address}` | Give the node a new mesh address. The answer is an e1 packet. **Advanced.** |
| `reset_node` | `{node_address} e3 60 01 00` | Take the node out of the mesh. It goes back to the name unpaired. **Advanced.** |

## How sure are we?

Nothing here was run on our own hardware.

**Well supported**

- Login, encryption and basic light control. The vendor app and an open client agree, and the client is used on real lights.
- Factory name `unpaired` and password `1234`.

**Maybe**

- Alarms, schedules, the motion sensor and the plug meter. From the app only.
- The plug meter's unit. The values are left raw.
- Commands for the newer Zigbee models. Only the outline is known.

**Not known**

- The real kelvin range of each model. The open client uses 6500 K down to 2700 K for all. Firmware 2.0.27 changed something about temperature.
- The units of the plug meter.
- The advertisement after byte 13 in the long form.
- The last firmware packet.
- Most of the Zigbee-over-Bluetooth commands.

## References

- [python-awox-mesh-light](https://github.com/Leiaz/python-awox-mesh-light)
- [home-assistant-awox](https://github.com/fsaris/home-assistant-awox)
- [AwoX mesh bulb user guide 2.1](https://www.awox.com/wp-content/uploads/2016/07/EN_UserGuideMESH_v2.1.pdf)
- [AwoX SMLm-C9 leaflet](https://www.awox.com/wp-content/uploads/2016/08/User_Guide_SMLm-C9_E27.pdf)
- [AwoX SMLm-c5 leaflet](https://www.awox.com/wp-content/uploads/2017/10/User_Guide_SMLm-c5_E14_GU10.pdf)
- [EGLO ESMLm-w9w leaflet](https://www.awox.com/wp-content/uploads/2017/09/User_Guide_ESMLm-w9w-E27_100Hx250L_v4.pdf)
