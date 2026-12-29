# NutriBullet Balance

> **Status**: Spec Available (untested)
> **Protocol**: BLE
> **Manufacturer**: NutriBullet
> **Manufacturer Status**: Unsupported

## Overview

A cup blender (NB-205) with a scale in its base. The vendor's app is gone from Google Play;
the scale and the run status can be read without it.

> **Warning:** writing a blend profile can run the blade motor, and no Bluetooth stop command
> is known. Unlock the cup or pull the plug to stop it. Profiles are marked advanced and must
> not be used in automations.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | `ble_direct` |
| Confidence | medium (from open-source clients, not tried) |

Look for the name `NutriBullet Balance`, or one starting with `UBN`. Connect and subscribe to
the scale, blend status and motor status. Close the vendor's app first: the blender takes one
phone at a time.

## Pairing

None found.

## Protocol Summary

| Characteristic | Value |
|---|---|
| `1bc50002` scale | Signed 32-bit, low byte first. Raw counts; negative is an empty scale |
| `18470002` blend status | 0 no cup locked, 2 finished with the cup on, 3 blending |
| `18470003` motor status | 0 off, 1 on, `69` just plugged in |
| `18470008` blend profile | Pairs of duration in quarter seconds and speed; speed 0 is a pause |

To get grams, note the raw value with nothing on the scale and with a known weight:
`(raw - empty) x known grams / (known raw - empty)`.

Whether writing a profile starts a locked-in cup at once is not known. The one public client
writes a profile every time it connects; a client that only reads should not.

See `device-specs/devices/nutribullet-balance.yaml` for the full spec.

## References

- [nightlark/nutribullet](https://github.com/nightlark/nutribullet)
- [User guide](https://nbmedia.imgix.net/media/NBB-user-guide-.pdf?dl)
