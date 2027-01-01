# Robo Wunderkind robotics kit

> **Status**: Spec Available (untested)
> **Protocol**: BLE
> **Manufacturer**: Robo Wunderkind
> **Manufacturer Status**: Active

## Overview

A building kit for children. The Main Block has the battery, the speaker and the radio. Motors, servos,
lights, buttons and sensors plug into it. The maker published a Python client,
[robopython](https://github.com/Robo-Wunderkind/robopython), and this page follows it.

Lift the model before you send a motor command. A motor runs until it gets speed 0.

Machine-readable spec: `device-specs/devices/robo-wunderkind.yaml`. Where this page and the spec
disagree, the spec wins.

## Identifying it

The name is `RW_` and the name the owner chose. The service is `aaaaaaaa-77f1-415f-9c9e-8a22a7f02242`.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | `ble_direct` |
| Confidence | medium |

Hold the power button for about 2 seconds. The block plays a sound and its four lights flash in turn.
Then connect. The guide says the robot cannot be used while it charges.

**Factory reset**: No reset steps were found.

## Pairing

Pairing required: No. The maker's client connects and writes without it.

## Protocol Summary

| UUID | Name | Properties |
|------|------|-----------|
| `aa000000-77f1-415f-9c9e-8a22a7f02242` | Answers and events | read, notify |
| `aa000001-77f1-415f-9c9e-8a22a7f02242` | Read done | write |
| `aa000002-77f1-415f-9c9e-8a22a7f02242` | Commands | write |
| `aa000003-77f1-415f-9c9e-8a22a7f02242` | Command accepted | notify |

A command is: the number of bytes that follow, the command, the number of data bytes, the data. For
example `04 50 02 00 00` stops motor 1. There is no checksum.

1. Turn on notifications for answers and for "command accepted".
2. Write a command and wait for "command accepted".
3. If it asked for something, read the answer. Then write a counter byte to "read done".

## How sure are we?

- **Well supported**: the characteristics and the commands, from the maker's own client
- **Maybe**: the battery level, which is probably a percentage
- **Maybe**: the service is in the advertisement. The clients look for the name.
- **Unknown**: the layout of the firmware version answer, and how a robot joins an MQTT broker
- **Not tested**: none of this was run on a device by this project.

## References

- [robopython](https://github.com/Robo-Wunderkind/robopython)
- [Robo Arduino BLE ESP32](https://github.com/JonRobo/Robo_Arduino_BLE_ESP32)
- [Main Block starter guide](https://www.robowunderkind.com/starter-guide/main-block)
