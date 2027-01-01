# Edifier headphones and speakers

> **Status**: Spec Available (untested)
> **Protocol**: BLE
> **Manufacturer**: Edifier
> **Manufacturer Status**: Active

## Overview

Edifier audio devices take short commands over Bluetooth LE: noise cancelling, game mode, media buttons, battery and more.

The frame and the commands are well known. The app carries a table with the Bluetooth numbers of 158 models.

## Hardware

| Property | Value |
|---|---|
| Radio | Bluetooth Classic for sound, Bluetooth LE or a serial port for control |
| Advertised name | `EDIFIER BLE` |
| Advertised service | 16-bit number per model, `3800` on the W820NB |

## Initial Setup

| Property | Value |
|---|---|
| Setup required | No |
| Method | `ble_direct` |
| Passphrase protection | not_applicable |
| Confidence | low |

The sound connection uses Classic Bluetooth. The control connection is separate.

1. Pair the headphones with your phone or computer for sound, as usual.
2. Connect to the same device over Bluetooth LE and turn on notifications.
3. Send the battery query. Expect: A reply that starts with bb.

**Factory reset**: No reset steps were found.

**New phone or network**: Nothing ties the device to one phone as far as we know.

## Pairing

Pairing is needed for sound. The code shows no separate pairing for control.

## Protocol Summary

| Service | Characteristic | Access | Role |
|---|---|---|---|
| Control `48093801-1a48-11e9-ab14-d663bd873d93` | `48090002-1a48-11e9-ab14-d663bd873d93` | write, write_without_response | Command |
| Control `48093801-1a48-11e9-ab14-d663bd873d93` | `48090001-1a48-11e9-ab14-d663bd873d93` | notify | Reply |

A model that advertises `XX00` has the control service `4809XX01-1a48-11e9-ab14-d663bd873d93`. The
spec lists the number of each model. Older models also use other characteristics, see `service_rule`
in the spec.

### Commands

| Name | Bytes (hex) or text | What it does | Evidence |
|---|---|---|---|
| `battery` | `aa 01 d0 21 94` | Ask for the battery level. | reported |
| `firmware_version` | `aa 01 c6 21 8a` | Ask for the firmware version. | reported |
| `read_name` | `aa 01 c9 21 8d` | Ask for the Bluetooth name. | reported |
| `read_noise_mode` | `aa 01 cc 21 90` | Ask for the noise mode. | reported |
| `read_game_mode` | `aa 01 08 20 cc` | Ask if game mode is on. | reported |
| `read_eq` | `aa 01 d5 21 99` | Ask for the sound preset. | hypothesis |
| `noise_off` | `aa 02 c1 01 21 87` | Noise cancelling off. | reported |
| `noise_cancelling` | `aa 02 c1 02 21 88` | Noise cancelling on. | reported |
| `ambient` | `aa 03 c1 03 06 21 90` | Let outside sound in, at the middle level. | reported |
| `game_mode_off` | `aa 02 09 00 20 ce` | Game mode off. | reported |
| `game_mode_on` | `aa 02 09 01 20 cf` | Game mode on. | reported |
| `play` | `aa 02 c2 00 21 87` | Play. | reported |
| `pause` | `aa 02 c2 01 21 88` | Pause. | reported |
| `volume_up` | `aa 02 c2 02 21 89` | Volume up. | reported |
| `volume_down` | `aa 02 c2 03 21 8a` | Volume down. | reported |
| `next` | `aa 02 c2 04 21 8b` | Next track. | reported |
| `previous` | `aa 02 c2 05 21 8c` | Previous track. | reported |
| `disconnect` | `aa 01 cd 21 91` | Drop the Bluetooth connection. | reported, advanced |
| `power_off` | `aa 01 ce 21 92` | Turn off. | reported, advanced |
| `re_pair` | `aa 01 cf 21 93` | Go to pairing mode. | reported, advanced |
| `clear_pairings` | `aa 01 c7 21 8b` | Forget every paired phone. | reported, advanced |
| `factory_reset` | `aa 01 07 20 cb` | Go back to factory settings. | reported, advanced |

| Command byte | Use |
|---|---|
| `05 06` | Prompt volume, read and set, 0 to 15 |
| `07` | Factory reset |
| `08 09` | Game mode, read and set |
| `c1 cc` | Noise mode, set and read |
| `c2` | Media buttons. 07 opens the voice assistant |
| `c3` | Playback state. 03 paused, 0d playing |
| `c4 d5` | Sound preset, set and read (d5 is disputed) |
| `c5` | Music volume |
| `c6` | Firmware version |
| `c7` | Forget pairings |
| `c8` | Bluetooth address |
| `c9 ca` | Name, read and set |
| `cd ce cf` | Disconnect, power off, pair again |
| `d0` | Battery in percent |
| `d1 d2 d3` | Switch-off timer: set (minutes, 16 bits, 0 is now), cancel, read |
| `d6 d7` | Switch off after silence, set and read |
| `d8` | List of supported features |
| `f0 f1` | Tap actions, read and set |
| `f2` | State of the two earbuds |
| `f7 f8` | Light, read and set |
| `f9 fa` | Voice prompts, read and set |
| `fb fc` | Wear detection, read and set |
| `37 38` | LHDC, read and set |
| `48 49` | LDAC, read and set |
| `43 to 47` | Own sound settings |
| `61 62` | Input source (speakers) |
| `66 67` | Speaker volume |
| `68` | Audio codec |
| `6a 6b` | Ambient light colour, read and set |
| `6c 6d` | Spatial sound |
| `7c 7d` | Two phones at once, read and set |
| `73 74` | Hearing protection |
| `84 85` | Smart light |
| `26 27` | Fit test |
| `8d 8e` | Head tracking |
| `a0 to a4` | FM radio |
| `10 dc de` | Firmware update |

See `device-specs/devices/edifier-connect-audio.yaml` for every field.

## How sure are we?

Well supported:

- The frame and its checksum. The app and an open client agree.
- Noise mode, battery and media buttons.

Maybes:

- The service numbers of models other than the W820NB. They come from the app only.
- What `d5` reports. The two sources disagree.
- The newer frame that starts with `aa ec`. Models that use it advertise company data that starts `e0 07`.

Still unknown:

- The layout of most replies.

## References

- [edifier-proto](https://github.com/GlitchPunkWTF/edifier-proto)
