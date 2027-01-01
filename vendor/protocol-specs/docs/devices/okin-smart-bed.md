# OKIN / DewertOkin adjustable beds

> **Status**: Spec available (untested)
> **Protocol**: BLE
> **Manufacturer**: DewertOkin
> **Manufacturer Status**: Active

## Overview

Control boxes for adjustable beds, sold inside many bed brands. Several different Bluetooth protocols exist. Look at the services after connecting to see which one a box speaks. All buttons are open to anyone in range.

## Hardware

| Property | Value |
|----------|-------|
| Boxes | CB24, CB24AB, CB27, CB1221, Dacheng, smartbed, standard, older CB |

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | Connect directly |
| Confidence | low |

**Factory reset**: Not found in our sources.

## Pairing

The sources do not show whether the device asks for a bond.

## Protocol Summary

| UUID | Name | Properties |
|------|------|-----------|
| `6e400001-b5a3-f393-e0a9-e50e24dcca9e` | **Serial port of CB24, CB27, CB1221, Dacheng and smartbed boxes** | |
| `6e400002-b5a3-f393-e0a9-e50e24dcca9e` | Command | write, write_without_response |
| `6e400003-b5a3-f393-e0a9-e50e24dcca9e` | Status | notify |
| `00001000-0000-1000-8000-00805f9b34fb` | **Standard box** | |
| `00001001-0000-1000-8000-00805f9b34fb` | Standard command | write, write_without_response |
| `00001002-0000-1000-8000-00805f9b34fb` | Standard status | notify |
| `0000ffe5-0000-1000-8000-00805f9b34fb` | **Older box, write side** | |
| `0000ffe9-0000-1000-8000-00805f9b34fb` | Older command | write, write_without_response |
| `0000ffe0-0000-1000-8000-00805f9b34fb` | **Older box, answer side** | |
| `0000ffe4-0000-1000-8000-00805f9b34fb` | Older status | notify |

### Commands

| Command | Bytes (hex) | Meaning |
|---------|-------------|---------|
| `stop` | `05 02 00 00 00 00 {side}` | Stop all movement. |
| `head_up` | `05 02 00 00 00 01 {side}` | Raise the head part. **Advanced.** |
| `head_down` | `05 02 00 00 00 02 {side}` | Lower the head part. **Advanced.** |
| `foot_up` | `05 02 00 00 00 04 {side}` | Raise the foot part. **Advanced.** |
| `foot_down` | `05 02 00 00 00 08 {side}` | Lower the foot part. **Advanced.** |
| `both_up` | `05 02 00 00 00 05 {side}` | Raise head and foot. **Advanced.** |
| `both_down` | `05 02 00 00 00 0a {side}` | Lower head and foot. **Advanced.** |
| `pillow_up` | `05 02 00 00 00 10 {side}` | Tilt the pillow part out. **Advanced.** |
| `pillow_down` | `05 02 00 00 00 20 {side}` | Tilt the pillow part in. **Advanced.** |
| `lumbar_out` | `05 02 00 00 00 40 {side}` | Push the lumbar support out. **Advanced.** |
| `lumbar_in` | `05 02 00 00 00 80 {side}` | Pull the lumbar support in. **Advanced.** |
| `zero_gravity` | `05 02 00 00 10 00 {side}` | Go to the zero gravity position. **Advanced.** |
| `lounge` | `05 02 00 00 20 00 {side}` | Go to the lounge position. **Advanced.** |
| `tv` | `05 02 00 00 40 00 {side}` | Go to the TV position. **Advanced.** |
| `anti_snore` | `05 02 00 00 80 00 {side}` | Go to the anti-snore position. **Advanced.** |
| `memory_1` | `05 02 00 01 00 00 {side}` | Go to memory position 1. **Advanced.** |
| `light_toggle` | `05 02 00 02 00 00 {side}` | Switch the under-bed light on or off. |
| `stretch` | `05 02 00 04 00 00 {side}` | Run the stretch movement. **Advanced.** |
| `flat` | `05 02 08 00 00 00 {side}` | Lower the bed until it is flat. **Advanced.** |
| `massage_stop` | `05 02 02 00 00 00 {side}` | Probably stops the massage. |
| `massage_toggle` | `05 02 00 00 01 00 {side}` | Start or stop the massage. |
| `massage_head_more` | `05 02 00 00 08 00 {side}` | More massage at the head. |
| `massage_head_less` | `05 02 00 80 00 00 {side}` | Less massage at the head. |
| `massage_foot_more` | `05 02 00 00 04 00 {side}` | More massage at the feet. |
| `massage_foot_less` | `05 02 01 00 00 00 {side}` | Less massage at the feet. |
| `massage_set` | `03 03 {part} {level} {side}` | Set one massage part. |
| `status_query` | `00 b0` | Ask for the massage state. |
| `alarm_query` | `00 c0` | Ask for the alarm. |
| `sb_stop` | `aa 00 00 01 02 00` | Smartbed box: stop all movement. |
| `sb_head_up` | `2a 00 00 01 01 04 01 00 00 00` | Smartbed box: raise the head part. **Advanced.** |
| `sb_head_down` | `2a 00 00 01 01 04 02 00 00 00` | Smartbed box: lower the head part. **Advanced.** |
| `sb_foot_up` | `2a 00 00 01 01 04 04 00 00 00` | Smartbed box: raise the foot part. **Advanced.** |
| `sb_foot_down` | `2a 00 00 01 01 04 08 00 00 00` | Smartbed box: lower the foot part. **Advanced.** |
| `sb_both_up` | `2a 00 00 01 01 04 05 00 00 00` | Smartbed box: raise head and foot. **Advanced.** |
| `sb_both_down` | `2a 00 00 01 01 04 0a 00 00 00` | Smartbed box: lower head and foot. **Advanced.** |
| `sb_pillow_up` | `2a 00 00 01 01 04 10 00 00 00` | Smartbed box: tilt the pillow part out. **Advanced.** |
| `sb_pillow_down` | `2a 00 00 01 01 04 20 00 00 00` | Smartbed box: tilt the pillow part in. **Advanced.** |
| `sb_lumbar_out` | `2a 00 00 01 01 04 40 00 00 00` | Smartbed box: push the lumbar support out. **Advanced.** |
| `sb_lumbar_in` | `2a 00 00 01 01 04 80 00 00 00` | Smartbed box: pull the lumbar support in. **Advanced.** |
| `sb_zero_gravity` | `2a 00 00 01 03 01 01` | Smartbed box: zero gravity position. **Advanced.** |
| `sb_lounge` | `2a 00 00 01 03 01 02` | Smartbed box: lounge position. **Advanced.** |
| `sb_tv` | `2a 00 00 01 03 01 03` | Smartbed box: TV position. **Advanced.** |
| `sb_anti_snore` | `2a 00 00 01 03 01 04` | Smartbed box: anti-snore position. **Advanced.** |
| `sb_memory_1` | `2a 00 00 01 03 01 05` | Smartbed box: memory position 1. **Advanced.** |
| `sb_flat` | `2a 00 00 01 03 01 09` | Smartbed box: flat position. **Advanced.** |
| `sb_light_on` | `aa 00 00 04 01 05 00 01 00 00 00 00` | Smartbed box: light on. Boxes with a colored light use 02 in byte 6. |
| `sb_light_off` | `aa 00 00 04 01 05 00 00 00 00 00 00` | Smartbed box: light off. Boxes with a colored light use 02 in byte 6. |
| `sb_light_query` | `2a 00 00 04 81 00` | Smartbed box: ask for the light state. |
| `sb_massage_on` | `2a 00 00 02 01 01 40` | Smartbed box: start the massage. |
| `sb_massage_off` | `2a 00 00 02 01 01 41` | Smartbed box: stop the massage. |
| `sb_massage_query` | `2a 00 00 02 81 01 ff` | Smartbed box: ask for the massage state. |
| `std_stop` | `a5 5a df 00 00 20 00` | Stop. |
| `std_head_up` | `a5 5a de 00 00 20 01` | Raise the head part. **Advanced.** |
| `std_head_down` | `a5 5a dd 00 00 20 02` | Lower the head part. **Advanced.** |
| `std_foot_up` | `a5 5a dc 00 00 20 03` | Raise the foot part. **Advanced.** |
| `std_foot_down` | `a5 5a db 00 00 20 04` | Lower the foot part. **Advanced.** |
| `std_pillow_up` | `a5 5a da 00 00 20 05` | Tilt the pillow part out. **Advanced.** |
| `std_pillow_down` | `a5 5a d9 00 00 20 06` | Tilt the pillow part in. **Advanced.** |
| `std_lumbar_out` | `a5 5a d8 00 00 20 07` | Push the lumbar support out. **Advanced.** |
| `std_lumbar_in` | `a5 5a d7 00 00 20 08` | Pull the lumbar support in. **Advanced.** |
| `std_both_up` | `a5 5a d4 00 00 20 0b` | Raise head and foot. **Advanced.** |
| `std_both_down` | `a5 5a d3 00 00 20 0c` | Lower head and foot. **Advanced.** |
| `std_zero_gravity` | `a5 5a 7f 00 00 20 60` | Zero gravity position. **Advanced.** |
| `std_lounge` | `a5 5a 7e 00 00 20 61` | Lounge position. **Advanced.** |
| `std_tv` | `a5 5a 7d 00 00 20 62` | TV position. **Advanced.** |
| `std_anti_snore` | `a5 5a 7c 00 00 20 63` | Anti-snore position. **Advanced.** |
| `std_memory_1` | `a5 5a 7b 00 00 20 64` | Memory position 1. **Advanced.** |
| `std_memory_2` | `a5 5a 7a 00 00 20 65` | Memory position 2. **Advanced.** |
| `std_flat` | `a5 5a 79 00 00 20 66` | Flat position. **Advanced.** |
| `std_light_toggle` | `a5 5a 5f 00 00 20 80` | Switch the light on or off. |
| `std_massage_on` | `a5 5a 5c 00 01 20 81 01` | Start the massage. |
| `std_massage_off` | `a5 5a 5d 00 01 20 81 00` | Stop the massage. |
| `std_status_query` | `a5 5a 8f 00 00 20 50` | Ask for the state. |
| `cb_stop` | `e6 fe 16 00 00 00 00 00 05` | Stop. |
| `cb_head_up` | `e6 fe 16 01 00 00 00 00 04` | Raise the head part. **Advanced.** |
| `cb_head_down` | `e6 fe 16 02 00 00 00 00 03` | Lower the head part. **Advanced.** |
| `cb_foot_up` | `e6 fe 16 04 00 00 00 00 01` | Raise the foot part. **Advanced.** |
| `cb_foot_down` | `e6 fe 16 08 00 00 00 00 fd` | Lower the foot part. **Advanced.** |
| `cb_zero_gravity` | `e6 fe 16 00 10 00 00 00 f5` | Zero gravity position. **Advanced.** |
| `cb_flat` | `e6 fe 16 00 00 00 08 00 fd` | Flat position. **Advanced.** |
| `cb_light_toggle` | `e6 fe 16 00 00 02 00 00 03` | Switch the light on or off. |

The same button masks are used by the serial port boxes (big-endian) and by the older box (little-endian).

A box whose name starts with `smartbed` and has 18 characters takes only the
`sb_` commands.

The app sends a movement again every 300 ms while the button is held, then
sends stop. Holding a position button for about 5 seconds overwrites that
position, so send position commands once.

The full machine-readable spec is `device-specs/devices/okin-smart-bed.yaml`.

## How sure are we?

**Well supported** (not run on hardware by us):

- The frame layouts, masks and both checksums, read from the vendor app.

**Maybes**:

- The older ffe5 box. The app uses it as a fallback.
- Whether one command moves the bed fully or only a little.

**Not known**:

- The name of most boxes.
- Whether `stretch` is a movement or a sixth position.
- The Wi-Fi side of the newer boxes.

## References

- [ha-adjustable-bed](https://github.com/kristofferR/ha-adjustable-bed)
- [smartbed-mqtt](https://github.com/richardhopton/smartbed-mqtt)
- [okin-bluetooth-bed](https://github.com/peternijssen/okin-bluetooth-bed)
- [DewertOkin manuals](https://www.dewertokin.com/contact/downloads/manuals/)
