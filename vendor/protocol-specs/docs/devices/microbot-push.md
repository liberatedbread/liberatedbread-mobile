# MicroBot Push

> **Status**: Spec Available (untested)
> **Protocol**: BLE
> **Manufacturer**: Naran (Prota)
> **Manufacturer Status**: Active

## Overview

A small finger robot that presses a button. The newer firmware and the older one use different messages, both worked out by open projects.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | `ble_direct` |
| Confidence | medium (not tried by this project) |

Connect and turn on notifications.

1. Switch the robot off and on. When the light blinks red, hold the button for about 5 seconds until it blinks red fast, then let go. Blue blinking means pairing mode.
2. Older firmware: turn on notifications on `2a98`, write `00 00 01 67` and 16 zero bytes, and wait for the answer. Then turn on notifications on `2a90` and write a random text.
3. Newer firmware (1.0.0.0 and later): do the same on `2a89` with the messages in the spec.
4. Touch the top of the robot.
5. Keep the 16-byte token it sends. Next time sign in with it first.

## Pairing

No Bluetooth bond. The robot hands out a token.

Touch the top of the robot when the client asks.

## Protocol Summary

Older firmware: write `00 00 01 67 <token>` to `2a98`, then `01` to `2a11` to push.

| Service | Characteristic | Use |
|---|---|---|
| `1831` | `2a98` | Token, older firmware |
| `1831` | `2a90` | Pairing, older firmware |
| `1831` | `2a14` | Light |
| `1831` | `2a89` | Everything, newer firmware |
| `1821` | `2a11` | Push |
| `1821` | `2a35` | Depth |
| `1821` | `2a12` | Unknown |

| Command | Sent | What it does |
|---|---|---|
| `start_pairing` | `00 00 01 67` and 16 zero bytes | Start pairing. |
| `send_token` | `00 00 01 67 <token>` | Sign in. |
| `push` | `01` | Push once. **Advanced.** |
| `set_depth` | `<depth>` | How far to push. |
| `set_light` | `01 <colour> 00 00 00 <duration>` | Show a colour. |

## How sure are we?

Good for the older firmware. The newer messages come from one open client.

Not known yet:

- What `2a12` does.
- What the parts of a newer message mean.
- How to read the battery.

See `device-specs/devices/microbot-push.yaml` for the full spec.
