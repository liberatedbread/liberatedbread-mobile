# haveltec ILOCKIT Bike Lock

> **Status**: Spec Available (untested)
> **Protocol**: BLE
> **Manufacturer**: haveltec

## Overview

A powered frame lock for bicycles. A client can read whether it is open, lock it,
unlock it and read the battery. Older firmware uses Bluetooth bonding. Newer
firmware and the Pro use their own key exchange.

## Initial Setup

Put the lock in pairing mode as the manual says. If it offers service `f00d`,
bond with it. If it only offers `f00f`, run the key exchange in the spec.

**Factory reset**: the app has a reset command, which erases the paired phones.
The steps without the app were not recorded.

## Protocol Summary

All UUIDs look like `0000xxxx-1212-efde-1523-785fef13d123`.

| Service | Characteristic | Role |
|---------|----------------|------|
| `f00d` | `baaa` | State: 0 open, 1 closed, 3 to 5 problems, 6 asks if the bike is still |
| `f00d` | `baab` | Answer to that: `0a` still, so lock; `09` moving, do not lock |
| `f00d` | `beee` | Write `01` to open, `02` to close |
| `f00f` | `baaa` | Key exchange and events, in the clear |
| `f00f` | `bbbb` | Encrypted commands |
| `180f` | `2a19` | Battery |

Messages on `f00f` end in a CRC-16. Examples: `01 00 03 00 27 a7` and
`01 00 04 00 b0 3e`. Encrypted messages use AES-256 CBC and a counter.

## How sure are we?

- **Read in the app's code**: both services, the key exchange and the commands.
- **Maybe**: which properties each characteristic has. They follow from use.
- **Unknown**: which Plus firmware moved from bonding to the key exchange. The app
  bonds with the Classic and uses the key exchange with the GPS and Pro.
- Nothing was sent to a lock.

## References

- [umstandsheini/ilockit_ha](https://github.com/umstandsheini/ilockit_ha)
- [gbertsch/ilockit-hass](https://github.com/gbertsch/ilockit-hass)
- [haveltec/ncs_ilockit_pro](https://github.com/haveltec/ncs_ilockit_pro)
- [ILOCKIT user manual](https://cdn.shopify.com/s/files/1/0655/9498/2667/files/ILOCKIT__UserManual_Online_Download.pdf?v=1789630518)
- [ILOCKIT Pro manual](https://cdn.shopify.com/s/files/1/0655/9498/2667/files/bedienungsanleitung_ILOCKIT-Pro_1-0_en.pdf?v=1717051816)

See `device-specs/devices/ilockit-bike-lock.yaml` for the full spec.
