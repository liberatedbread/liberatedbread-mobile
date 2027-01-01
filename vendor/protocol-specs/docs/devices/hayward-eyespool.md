# Hayward Pool Heat Pumps with EyesPool

> **Status**: Spec Available (untested)
> **Protocol**: BLE (Modbus), cloud
> **Manufacturer**: Hayward

## Overview

Pool heat pumps for the EyesPool Connect app. The Bluetooth models pass Modbus
messages. There are three kinds of module, told apart by the start of the Bluetooth
address. Each kind has its own registers.

## Initial Setup

Use the EyesPool Connect app. To use the messages here, first look at the services
of your own module.

**Factory reset**: not recorded.

## Protocol Summary

The heat pump sends blocks of 45 registers. The phone answers each one. To switch the
heat pump, the phone writes register 1011. The app finds the channel by its write and
notify properties. On `03:49` modules the service starts with `0000ff01`.

| Value | `09:01` | `08:06` | `03:49` |
|-------|---------|---------|---------|
| Power | 1011 | 1011 | 1011 |
| Mode: 0 cool, 1 heat, 2 automatic | 1012 | not used | 1012 |
| Target cool, heat, automatic (0.1 C) | 1135, 1136, 1137 | heat 1046 | 1073, 1074, 1075 (likely) |
| Temperatures T01 to T06 (0.1 C) | 2045 to 2050 | 2046 to 2051 | 2029 to 2034 |

Do not write a register from the wrong column. On `09:01` modules, 1074 is a fan setting.

## How sure are we?

- **Read in the app's code**: the frame, the registers and the answers. The CRC of
  each answer is correct.
- **Maybe**: which target is which on `03:49` modules.
- **Unknown**: the exact UUIDs and the Bluetooth name.

## References

- [grandalos/hayward](https://github.com/grandalos/hayward)
- [Hayward: connected products](https://www.hayward.fr/article/les-solutions-connectees-by-hayward)

See `device-specs/devices/hayward-eyespool.yaml` for the full spec.
