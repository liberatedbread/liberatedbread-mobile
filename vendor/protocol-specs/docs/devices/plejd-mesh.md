# Plejd lighting mesh

> **Status**: Spec available (untested)
> **Protocol**: BLE
> **Manufacturer**: Plejd
> **Manufacturer Status**: Active

## Overview

Swedish in-wall dimmers, relays, blind and heating controllers. They form one Bluetooth mesh. Connect to any one of them to control all. Messages are encrypted with a key that belongs to the site. The key comes from the Plejd account, once.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes |
| Method | Plejd app |
| Confidence | medium |

**Factory reset**: Not found in our sources.

## Pairing

No Bluetooth bond. The client proves that it has the site key. See protocol_details.

## Protocol Summary

| UUID | Name | Properties |
|------|------|-----------|
| `31ba0001-6085-4726-be45-040c957391b5` | **Plejd mesh** | |
| `31ba0003-6085-4726-be45-040c957391b5` | Light levels | write, notify |
| `31ba0004-6085-4726-be45-040c957391b5` | Mesh command | write |
| `31ba0005-6085-4726-be45-040c957391b5` | Mesh events | read, notify |
| `31ba0009-6085-4726-be45-040c957391b5` | Login | read, write |
| `31ba000a-6085-4726-be45-040c957391b5` | Ping | read, write |

### Commands

| Command | Bytes (hex) | Meaning |
|---------|-------------|---------|
| `poll_levels` | `01` | Ask for the state of every output. |
| `turn_on` | `{addr} 01 10 00 97 01` | Switch an output on. Bytes before encryption. See protocol_details. |
| `turn_off` | `{addr} 01 10 00 97 00` | Switch an output off. Bytes before encryption. See protocol_details. |
| `set_level` | `{addr} 01 10 00 98 01 {level} {level}` | Switch on and set the level. Bytes before encryption. See protocol_details. |
| `set_color_temperature` | `{addr} 01 10 04 20 03 01 11 {mired}` | Set the white tone. Bytes before encryption. See protocol_details. |
| `cover_position` | `{addr} 01 10 04 20 03 08 27 01 {level} {level}` | Move a blind. Bytes before encryption. See protocol_details. **Advanced.** |
| `cover_stop` | `{addr} 01 10 04 20 03 08 07 00` | Stop a blind. Bytes before encryption. See protocol_details. |
| `run_scene` | `00 01 10 00 21 {scene}` | Run a scene. Bytes before encryption. See protocol_details. |
| `set_target_temperature` | `{addr} 01 10 04 5c {temp}` | Set the target of a thermostat, in tenths of a degree. Bytes before encryption. See protocol_details. **Advanced.** |
| `set_thermostat_mode` | `{addr} 01 10 04 5f {mode}` | 7 is normal, 0 is off. **Advanced.** |
| `read_color_temperature` | `{addr} 01 02 01 01 00` | Ask for the white tone. |
| `start_login` | `00` | Ask for a challenge. Then read 16 bytes. |

The same encryption step works in both directions. The commands above are shown before encryption.

The full machine-readable spec is `device-specs/devices/plejd-mesh.yaml`.

## How sure are we?

**Well supported** (not run on hardware by us):

- Login, encryption, on, off and level, from a client that many people use.

**Maybes**:

- Blind direction.

**Not known**:

- How the site key is put into a new device.
- The messages of the Plejd gateway on the network.

## References

- [hass-plejd](https://github.com/thomasloven/hass-plejd)
- [hassio-plejd](https://github.com/icanos/hassio-plejd)
- [homebridge-plejd](https://github.com/blommegard/homebridge-plejd)
- [ha-plejd](https://github.com/klali/ha-plejd)
