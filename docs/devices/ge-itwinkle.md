# GE iTwinkle Bluetooth lights and trees

> **Status**: Spec Available (untested)
> **Protocol**: Bluetooth Classic RFCOMM/SPP
> **Manufacturer**: GE (app by Kywoo)
> **Manufacturer Status**: Unsupported

## Overview

GE iTwinkle color light strings and pre-lit trees. A host opens a Bluetooth serial port and writes ten bytes for each change. There is no account and no cloud.

GE also sold a Wi-Fi iTwinkle with a different protocol: see [GE iTwinkle Wi-Fi](ge-itwinkle-wifi.md).

The machine-readable spec is `device-specs/devices/ge-itwinkle.yaml`.

## Hardware

| Property | Value |
|----------|-------|
| Light sets | 00650, 00651 (36 lights) |
| Trees | 00684 (50 lights and a speaker) |
| Same messages in the app | 00680, 00681, 00682 |
| Single lights | 00610, 00612: other, shorter messages |
| Name | Starts with the model code |
| Service | `00001101-0000-1000-8000-00805f9b34fb`, or channel 6 |

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes |
| Method | `bt_classic_pairing` |
| Passphrase protection | `not_applicable` |
| Confidence | Medium |

Plug the lights in, pair in the host's Bluetooth settings, then open the serial port.

1. Plug the lights in and close the iTwinkle app on every phone nearby.
2. Pair with the name that starts with the model code. No PIN is asked for on the tree.
3. Open an RFCOMM socket to SPP. Use SDP, or channel 6.

**Factory reset:** No reset was found.

**Rebinding:** Any host can pair. Nothing is tied to a network.

## Pairing

| Property | Value |
|----------|-------|
| Pairing required | Not known |
| Security mode | `just_works` |
| Bonding | optional |
| Confidence | low |

The app opens an insecure socket, which does not force pairing. A Linux user reports no PIN on the tree.

## Protocol Summary

A message is `ff`, a command, then values, ten bytes in all. Unused bytes are `00`. Colors go blue, green, red, each 0 to 15. The lights send back nothing useful.

| Command | Message | What it does |
|---------|---------|--------------|
| `set_color` | `ff 28 fe {blue} {green} {red} 00 00 00 00` | Show one color on every light. Each channel is 0 to 15. The order on the wire is blue, green, red. The app sends this while a finger moves over the color wheel. An open client says this is the form that is saved. The two disagree. |
| `preview_color` | `ff 18 fe {blue} {green} {red} 00 00 00 00` | Show one color on every light. The app sends this when the finger leaves the color wheel. An open client says this form is not saved, and that both look the same. |
| `turn_off` | `ff 28 fe 00 00 00 00 00 00 00` | All lights dark. It is set_color with every channel at zero. An open client uses this as off. |
| `turn_on_white` | `ff 28 fe 0f 0f 0f 00 00 00 00` | All lights white at full. There is no separate on command. |
| `set_brightness` | `ff 04 {level} 00 00 00 00 00 00 00` | Set the brightness and save it. 254 is brightest. |
| `preview_brightness` | `ff 04 {level} 01 00 00 00 00 00 00` | Set the brightness without saving it. The app sends 01 in the fourth byte while the slider moves. |
| `set_bulb` | `ff 06 {bulb} fe {blue} {green} {red} 00 00 00` | Set one bulb. The app keeps the index below 50. Wait about a second after a whole-string color, then 20 to 35 ms between bulbs. |
| `pattern_color` | `ff 01 fe {blue} {green} {red} 00 00 00 00` | Set the color the next pattern uses. |
| `pattern_fade` | `ff 21 00 00 00 00 00 00 00 00` | Start the Fade pattern. |
| `pattern_cascading` | `ff 22 fe 0f 00 00 00 00 00 00` | Start the Cascading pattern. |
| `pattern_circular` | `ff 23 00 00 00 00 00 00 00 00` | Start the Circular pattern. |
| `pattern_tip_to_toe` | `ff 24 00 00 00 00 00 00 00 00` | Start the Tip 2 Toe pattern. |
| `pattern_sparkling` | `ff 25 fe 0f 00 00 00 00 00 00` | Start the Sparkling pattern. |
| `pattern_rainbow_chase` | `ff 26 00 00 00 00 00 00 00 00` | Start the Rainbow Chase pattern. |
| `pattern_multi` | `ff 27 00 00 00 00 00 00 00 00` | Start the Multi pattern. |
| `song_1` | `ff d1 00 00 00 00 00 00 00 00` | Play song 1. Trees with a speaker. |
| `song_2` | `ff d2 00 00 00 00 00 00 00 00` | Play song 2. Trees with a speaker. |
| `song_3` | `ff d3 00 00 00 00 00 00 00 00` | Play song 3. Trees with a speaker. |
| `song_4` | `ff d4 00 00 00 00 00 00 00 00` | Play song 4. Trees with a speaker. |
| `song_5` | `ff d5 00 00 00 00 00 00 00 00` | Play song 5. Trees with a speaker. |
| `song_6` | `ff d6 00 00 00 00 00 00 00 00` | Play song 6. Trees with a speaker. |
| `song_7` | `ff d7 00 00 00 00 00 00 00 00` | Play song 7. Trees with a speaker. |
| `song_all` | `ff df 00 00 00 00 00 00 00 00` | Play every song. Trees with a speaker. |
| `music_pause` | `ff dd 00 00 00 00 00 00 00 00` | Pause the music. |
| `music_resume` | `ff de 00 00 00 00 00 00 00 00` | Resume the music. |
| `set_volume` | `ff dc {volume} 00 00 00 00 00 00 00` | Set the speaker volume, 0 to 30. The app sends it twice, one second apart. |

## How sure are we?

Nothing here was run on our own hardware.

**Well supported**

- The ten-byte messages, from the vendor app. Other people say the tree and the 36-light set obey them.
- The color order.

**Maybe**

- Message length on 36-light sets. One open client sends 11 bytes with `ff` at the end. Try 10 first.
- The messages for the single lights 00610 and 00612.
- The tap effects and the hidden test panel. They are in the spec, not offered as commands.

**Not known**

- Whether 36-light sets want 10 or 11 bytes.
- Which products the codes 00680, 00681 and 00682 are.
- What the single-light models really accept.
- Whether the lights ever send anything back.
- The look of the tap effects and the test panel effects.

## References

- [GE iTwinkle Bluetooth FAQ](https://support.geholidaylighting.com/hc/en-us/articles/115000513714-FAQ-iTwinkle-Bluetooth)
- [pyTwinkle](https://github.com/natejgreene/pyTwinkle)
- [homebridge-itwinkle-tree](https://github.com/jedis00/homebridge-itwinkle-tree)
