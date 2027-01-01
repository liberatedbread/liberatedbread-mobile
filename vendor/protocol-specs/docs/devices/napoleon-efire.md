# Napoleon eFIRE Fireplaces

> **Status**: Spec Available (untested)
> **Protocol**: BLE
> **Manufacturer**: Napoleon
> **Manufacturer Status**: Active

## Overview

Gas fireplaces with the Napoleon eFIRE Bluetooth controller. It sets flame, blower, night light, ember lights and a timer.

!!! warning "Safety"
    These commands light a gas fire. Only light it when somebody is in the room and nothing is in front of the glass. Losing the Bluetooth link does not put the fire out. Keep the wall switch or remote and the gas valve within reach.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | `ble_direct` |
| Confidence | medium (not tried by this project) |

Connect and turn on notifications.

1. Connect and turn on notifications on ff02.
2. Send send_password. Expect: Reply ab bb 04 c5 35 f4 55.
3. Ask for get_cmd1 and get_cmd2 before changing anything.

## Pairing

No Bluetooth pairing. The controller expects its own password after connecting.

## Protocol Summary

Frame: `ab aa <length> <command> <data> <xor> 55`. Replies start `ab bb`. The XOR covers length, command and data.

Settings bytes: `27` holds power (bit 0), thermostat (1), night light (4-6), pilot (7). `28` holds flame (0-2), aux (3), blower (4-6), split flow (7).

| Service | Characteristic | Use |
|---|---|---|
| `ff00` | `ff01` | Requests |
| `ff00` | `ff02` | Replies |

| Command | Sent | What it does |
|---|---|---|
| `power_on` | `ab aa 04 c4 ff 3f 55` | Light the burner. **Advanced.** |
| `power_off` | `ab aa 04 c4 00 c0 55` | Turn the burner off. |
| `led_on` | `ab aa 06 b1 ff ff ff 48 55` | Ember lights on. |
| `led_off` | `ab aa 06 b1 00 00 00 b7 55` | Ember lights off. |
| `set_led_color` | `ab aa 06 c1 <red> <green> <blue> <checksum> 55` | Ember light colour. |
| `led_mode_ember` | `ab aa 04 f1 10 e5 55` | Ember light effect: glowing embers. |
| `led_mode_ember_off` | `ab aa 04 f1 15 e0 55` | Stop that effect. |
| `led_mode_cycle` | `ab aa 04 f1 20 d5 55` | Ember light effect: colour cycle. |
| `led_mode_cycle_off` | `ab aa 04 f1 25 d0 55` | Stop that effect. |
| `led_mode_hold` | `ab aa 04 f1 30 c5 55` | Ember light effect: one steady colour. |
| `led_mode_hold_off` | `ab aa 04 f1 35 c0 55` | Stop that effect. |
| `set_cmd1` | `ab aa 05 27 00 <settings> <checksum> 55` | Write the first settings byte: power, thermostat, night light and pilot together. **Advanced.** |
| `set_cmd2` | `ab aa 05 28 00 <settings> <checksum> 55` | Write the second settings byte: flame, aux, blower and split flow together. **Advanced.** |
| `set_timer` | `ab aa 06 c3 <hours> <minutes> <enabled> <checksum> 55` | Set the shut-off timer and turn it on or off. |
| `send_password` | `ab aa 07 c5 <password> <checksum> 55` | Sign in with the four-digit password. |
| `start_password_change` | `ab aa 04 c6 f5 37 55` | The next password sent becomes the new one. **Advanced.** |
| `reset_password` | `ab aa 04 c6 3f fd 55` | Reset the password. **Advanced.** |
| `get_led_power` | `ab aa 03 e0 e3 55` | Ask whether the ember lights are on. |
| `get_led_color` | `ab aa 03 e1 e2 55` | Ask for the ember light colour. |
| `get_led_mode` | `ab aa 03 e2 e1 55` | Ask for the ember light effect. |
| `get_cmd1` | `ab aa 03 e3 e0 55` | Ask for the first settings byte. |
| `get_cmd2` | `ab aa 03 e4 e7 55` | Ask for the second settings byte. |
| `get_timer` | `ab aa 03 e6 e5 55` | Ask for the timer. |
| `get_power` | `ab aa 03 e7 e4 55` | Ask whether the burner is on. |
| `get_ble_version` | `ab aa 03 f2 f1 55` | Ask for the Bluetooth firmware version. |
| `get_mcu_version` | `ab aa 03 f3 f0 55` | Ask for the controller firmware version. |

## How sure are we?

Good for the frame, power, password and settings bytes: an open client uses them. The timer and light effect frames are in the client and the app.

Not known yet:

- Which models have the blower, aux relay or split flow.

See `device-specs/devices/napoleon-efire.yaml` for the full spec.
