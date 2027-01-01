# Hohem iSteady Gimbals

> **Status**: Spec Available (untested)
> **Protocol**: BLE
> **Manufacturer**: Hohem

## Overview

Gimbals for phones and cameras. A client can read battery, angles and mode, and
can centre the gimbal or change its mode.

## Initial Setup

Turn the gimbal on. Look for a name such as `SV3-` and a unit number. Connect,
subscribe to `ffe2` and write to `ffe1`.

**Factory reset**: not recorded.

## Protocol Summary

A frame is `aa 55`, length, `00`, command, data, sum, `ff`.

| Bytes | Effect |
|-------|--------|
| `aa 55 06 00 00 34 3a ff` | Read the Bluetooth version |
| `aa 55 06 00 00 49 4f ff` | Read the battery and state |
| `aa 55 06 00 00 84 8a ff` | Read angles and mode |
| `aa 55 06 00 00 47 4d ff` | Centre |

## How sure are we?

- **Tested by another developer on an iSteady V3**: the frame, versions and centre.
- **Checked in the Hohem app**: the services.
- **Maybe**: the mode commands, other models and the units of the angles.
- **Unknown**: the battery scale.

## References

- [robots/hohem_gimbal_v3](https://github.com/robots/hohem_gimbal_v3)
- [oscgre21/hohem-gimbal](https://github.com/oscgre21/hohem-gimbal)
- [arremessador/stick_hohem](https://github.com/arremessador/stick_hohem)

See `device-specs/devices/hohem-gimbal.yaml` for the full spec.
