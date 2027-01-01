# Fellow Stagg EKG+

> **Status**: Spec available, untested
> **Protocol**: BLE GATT
> **Manufacturer**: Fellow (active)

## Overview

The Bluetooth version of the Stagg EKG kettle. A local client can read the temperature, target and base contact, set the target, and switch the heater. No account is needed.

For the Wi-Fi model see [Stagg EKG Pro](fellow-stagg-ekg-pro.md).

The machine-readable spec is [`fellow-stagg-ekg.yaml`](https://github.com/liberatedbread/liberatedbread-protocol-specs/blob/main/device-specs/devices/fellow-stagg-ekg.yaml).

## Initial setup and pairing

| Property | Value |
|---|---|
| Setup required | No. Bluetooth is on as delivered |
| Found by | Service `00001820`, shared with old Acaia scales. Pick it from a list |
| Pairing | None |

If Bluetooth is off: lift the kettle, press the knob, hold it for 5 seconds or more, choose
"Bluetooth enabled" and press to save.

**Factory reset**: not known.

## Safety

The heater can be switched on with no water in the kettle. Nothing in the data shows the
water level. Heat on is marked advanced and has no entity.

## Protocol summary

Service `00001820-0000-1000-8000-00805f9b34fb`, characteristic
`00002a80-0000-1000-8000-00805f9b34fb`.

Subscribe, then write this without response:

`ef dd 0b 30 31 32 33 34 35 36 37 38 39 30 31 32 33 34 9a 6d`

| Action | Bytes |
|---|---|
| Heat on | `ef dd 0a 00 00 01 01 00` |
| Heat off | `ef dd 0a 04 00 00 04 00` |
| Target 200 | `ef dd 0a 00 01 c8 c8 01` |

State frames start `ef dd` and can be split over notifications.

| Type | Meaning |
|---|---|
| 00 | Power |
| 01 | Hold |
| 02 | Target temperature, then unit: 0 °C, 1 °F |
| 03 | Current temperature, then unit |
| 04 | Countdown |
| 08 | 0 lifted, 1 on the base |

Temperatures are whole degrees in the unit the kettle shows.

## How sure are we?

**Well supported**: the handshake, commands and temperature frames. Two clients agree.

**Maybe**:

- The countdown, type 04. Its unit is not known.
- Types 05, 06 and 07 are not decoded.
- The temperature limits are the clients' own choices.
- The advertised name was never recorded.

## References

- [fellow-stagg-ekg-plus](https://github.com/tlyakhov/fellow-stagg-ekg-plus)
- [stagg-ekg-plus](https://github.com/calvinmclean/stagg-ekg-plus)
- [Fellow: enable Bluetooth](https://help.fellowproducts.com/hc/en-us/articles/360021369371-How-to-enable-Bluetooth-on-the-Stagg-EKG-Electric-Kettle)
