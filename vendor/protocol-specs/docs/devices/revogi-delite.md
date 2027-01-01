# Revogi Delite Bluetooth Lights

> **Status**: Spec Available (untested)
> **Protocol**: BLE
> **Manufacturer**: Revogi Innovation Co., Ltd.
> **Manufacturer Status**: Unsupported

## Overview

Bluetooth bulbs, light strips and a candle that use Revogi's Delite app: LTB012 and
LTB211 bulbs, LTB210 and LTB010 strips, and the LTB006 candle. Some were sold under
the Satechi name. They need no account or hub, and the Android app starts no pairing itself.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | `ble_direct` |
| Advertised names | `DELIGHT`, `BLEBULB` (both also with a number), `SATECHILED-0`, `LEDBELF` |
| Confidence | medium (from the vendor's app and community packets, not tried) |

Turn the light on and connect. The owner can rename a light, so a different name
does not rule it out. The factory reset is a Bluetooth command, in the app under the
light's own settings; there is no button or switch sequence.

If a light goes off whenever you disconnect, the app's proximity setting is probably on.

## Pairing

The Android app starts none, and it uses no key or password, so expect anyone in range
to be able to control the light. Revogi's iOS help mentions a system pairing request, so
some lights or phones may ask for one; that was not tested.

## Protocol Summary

Service `fff0`; write to `fff3`, replies on `fff4`. The service number is shared with
many unrelated products, so do not match on it alone.

```
0f <length> <command> 00 … <check> ff ff
```

- The frame is four bytes longer than its length byte says.
- The check byte is **one more than** the sum of the bytes from the third byte on. A
  light ignores a frame with the wrong check byte.
- Colour: `0f 0d 03 00 R G B brightness temperature mode 00 00 00 00 check ff ff`.
  Brightness is 0–200; 254 turns the light on as it was and 255 turns it off.
- Leave 50 ms between writes to different lights.

| Action | Frame |
|---|---|
| On | `0f 0d 03 00 00 00 00 fe 00 00 00 00 00 00 02 ff ff` |
| Off | `0f 0d 03 00 00 00 00 ff 00 00 00 00 00 00 03 ff ff` |
| Ask for the state | `0f 05 04 00 00 00 05 ff ff` |

The spec format cannot describe a sum that starts at one, so the spec has complete
frames for common colours and effects, and gives the layout for the rest.

See `device-specs/devices/revogi-delite.yaml` for the full spec.

## References

- [LTB012 quick guide (PDF)](https://www.revogi.com/support/wp-content/uploads/2016/06/LTB012-Bluetooth-Smart-Bulb.pdf)
- [LTB211 manual (PDF; German, French, Italian)](https://www.revogi.com/support/wp-content/uploads/2016/01/LTB211-Smart-Bluetooth-Light-Bulb-de-fr-it.pdf)
- [node-smart-bulb](https://github.com/kprinssu/node-smart-bulb) (MIT, archived)
