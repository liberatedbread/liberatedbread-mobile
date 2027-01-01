# De'Longhi Coffee Link machines

> **Status**: Spec available, untested
> **Protocol**: BLE GATT
> **Manufacturer**: De'Longhi (active)

## Overview

Bean-to-cup machines such as Dinamica Plus and PrimaDonna Elite that use the Coffee Link app over Bluetooth. A local client can read the state and alarms, wake the machine, change settings and make drinks. No account is needed.

Machines that use the app over Wi-Fi are not covered.

The machine-readable spec is [`delonghi-coffee-link.yaml`](https://github.com/liberatedbread/liberatedbread-protocol-specs/blob/main/device-specs/devices/delonghi-coffee-link.yaml).

## Initial setup and pairing

| Property | Value |
|---|---|
| Setup required | No |
| Found by | Service `00035b03-58e6-07dd-021a-08123a000300` (low confidence) |
| Pairing | None |
| Connections | One. Close Coffee Link first |

The service belongs to a serial module that other makers use too. Send `read_status` and
check for a reply starting `d0 12 75` with a good checksum before anything else.

**Factory reset**: not known.

## Safety

Drinks pour at once. They are marked advanced and have no entity. Turning the machine on
also rinses hot water through the spout.

## Protocol summary

One characteristic, `…0301`, takes writes and sends replies.

`0d`, length, request, flags, payload, 2-byte CRC. Replies start `d0`. The CRC is
polynomial `0x1021`, start `0x1d0f`, high byte first.

| Action | Frame |
|---|---|
| Status | `0d 05 75 0f da 25` |
| Turn on | `0d 07 84 0f 02 01 55 12` |
| Standby (some models) | `0d 07 84 0f 01 01 00 41` |
| Stop espresso | `0d 08 83 f0 01 02 06 9d e1` |

Status reply, 19 bytes:

| Byte | Meaning |
|---|---|
| 4 | Accessory |
| 5–6 | Switches, low byte first |
| 7–8 | Alarms, low byte first |
| 9 | State: 0 standby, 1 turning on, 7 ready or pouring, 8 rinsing |
| 10 | Step. 0 with state 7 means ready |
| 11 | Progress, percent |
| 12–13 | More alarms |
| 17–18 | CRC |

## How sure are we?

**Well supported**: the frame, CRC, status, turn on and the basic drinks. Several projects
agree and every checksum was recomputed.

**Maybe**:

- Standby. It works on some models and not on Dinamica Plus.
- What the accessory numbers mean. Two projects disagree.
- State 6: recovery in one project, brewing in another.
- The litres of water. One client divides counter 106 by 2000.
- The advertised name. One client expects D, digits from the product code, and two more characters.

One upstream sample has a wrong checksum: `43d0` should be `43eb`.

## References

- [longshot](https://github.com/mmastrac/longshot)
- [home_assistant_delonghi_primadonna](https://github.com/Arbuzov/home_assistant_delonghi_primadonna)
- [ha-delonghi-primadonna](https://github.com/Kannix2005/ha-delonghi-primadonna)
- [cafy](https://github.com/manekinekko/cafy)
