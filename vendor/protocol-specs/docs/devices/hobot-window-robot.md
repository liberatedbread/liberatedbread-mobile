# HOBOT Window Cleaning Robots

> **Status**: Spec Available (untested)
> **Protocol**: BLE
> **Manufacturer**: HOBOT

## Overview

Window robots with simple Bluetooth commands. The LEGEE floor robots in the same
app use the Tuya cloud and are not covered.

## Initial Setup

Fix the safety rope and turn the robot on. Look for the name
`HOBOT`, connect and subscribe to `fff1`.

**Factory reset**: not recorded.

## Protocol Summary

A command has 7 bytes: `53`, command, two values, `00`, `45` and an exclusive-or
check.

| Bytes | Effect |
|-------|--------|
| `53 f1 00 00 00 45 e7` | Ask the 368 or 388 for the model |
| `55 aa 00 04 10 00 00 00 eb` | Ask a newer robot for its model and versions |
| `53 01 00 00 00 45 17` | Clean, up first |
| `53 04 00 00 00 45 12` | Stop |

## How sure are we?

- **Read in the app's code**: the Bluetooth name, frames, commands and messages.
- **Unknown**: the status layout of the SP10.

## References

- [HOBOT LEGEE-688 manual](http://www.hobot.com.tw/legee_document/LEGEE688UM_EN.pdf)

See `device-specs/devices/hobot-window-robot.yaml` for the full spec.
