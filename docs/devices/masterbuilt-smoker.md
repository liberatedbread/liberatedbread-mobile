# Masterbuilt Bluetooth Smokers

> **Status**: Spec Available (untested)
> **Protocol**: BLE
> **Manufacturer**: Masterbuilt
> **Manufacturer Status**: Active

## Overview

Electric smokers with Bluetooth. A client can read the smoker and meat probe temperatures and set the time and heat.

!!! warning "Safety"
    These commands turn on a heater that runs for hours. Only start it when somebody is there, outdoors and with the door shut. Losing the Bluetooth link does not stop it.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | `ble_direct` |
| Confidence | medium (not tried by this project) |

Connect and turn on notifications.

1. Hold CONNECT for 2 seconds, until the long beep. On older smokers hold SET TEMP until the long beep.
2. Scan. In pairing mode the manufacturer data is 16 bytes: an 8-byte address field and an 8-byte code.
   Many Bluetooth libraries give the first two bytes separately, as the company number. Put them back in front.
3. Connect, turn on notifications on fff2 and fff4, and send pair with the two XORed. Expect: A reply on fff2 starting 0a or 0b.
4. Keep the code. Later connections send the same message.

## Pairing

The smoker checks its own code, not a Bluetooth bond.

If the door is opened while cooking, newer smokers only report until their Bluetooth button is pressed.

## Protocol Summary

Status messages arrive on `fff4`. The layouts of the older and the newest ("Config5") smokers differ, so read before writing. Temperatures in status are 16-bit decimal floats.

| Service | Characteristic | Use |
|---|---|---|
| `426f7567-6854-6563-2d57-65694c69fff0` | `426f7567-6854-6563-2d57-65694c69fff1` | Pairing write |
| `426f7567-6854-6563-2d57-65694c69fff0` | `426f7567-6854-6563-2d57-65694c69fff2` | Pairing reply |
| `426f7567-6854-6563-2d57-65694c69fff0` | `426f7567-6854-6563-2d57-65694c69fff3` | Settings write |
| `426f7567-6854-6563-2d57-65694c69fff0` | `426f7567-6854-6563-2d57-65694c69fff4` | Status |
| `426f7567-6854-6563-2d57-65694c69fff0` | `426f7567-6854-6563-2d57-65694c69fff5` | Wi-Fi and cloud data |
| `180a` | | Device information |

| Command | Sent | What it does |
|---|---|---|
| `pair` | `0e 08 <answer>` | Send the pairing answer. |
| `disconnect` | `0f` | Tell the smoker the client is leaving. |
| `set_legacy` | `a1 <flags> <functions> <minutes> <temperature> <broiler> <smoke>` | Older smokers: write all settings. **Advanced.** |
| `set_power_legacy` | `a1 <unit> <power>` | Older smokers: power on or off. **Advanced.** |
| `set_config5` | `a4 <flags> <functions> <minutes> <temperature_1> <temperature_2> <levels>` | Newest smokers: write all settings. **Advanced.** |

## How sure are we?

Read from the app, not seen on a smoker. The status layout is clear.

Not known yet:

- Full layout of b3, b4 and b5.

See `device-specs/devices/masterbuilt-smoker.yaml` for the full spec.
