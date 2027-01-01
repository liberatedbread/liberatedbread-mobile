# La Marzocco home espresso machines

> **Status**: Spec Available (untested)
> **Protocol**: BLE
> **Manufacturer**: La Marzocco
> **Manufacturer Status**: Active

## Overview

Home espresso machines: Linea Micra, Linea Mini, Linea Mini R and GS3. With the machine's token a
client can turn it on and off, read the boilers and the tank, set temperatures and follow a shot
as it runs. The cloud is not needed for that.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes |
| Method | `ble_direct`, `cloud_account` |
| Confidence | medium |

**Factory reset**: No reset steps were found.

## Pairing

Pairing required: No. Security mode: `app_layer`. No Bluetooth bond. The token logs a client in. Pairing mode is only for reading the token.

## Protocol Summary

| UUID | Name | Properties |
|------|------|-----------|
| `d30a7847-e12b-09a8-b04b-8e0922a9abab` | Machine | service |
| `0d0b7847-e12b-09a8-b04b-8e0922a9abab` | Login | read, write |
| `0c0b7847-e12b-09a8-b04b-8e0922a9abab` | Token | read |
| `0a0b7847-e12b-09a8-b04b-8e0922a9abab` | Settings | read, write |
| `0b0b7847-e12b-09a8-b04b-8e0922a9abab` | Commands | read, write |
| `0e0b7847-e12b-09a8-b04b-8e0922a9abab` | Live data | notify |

### Talk to it

1. Write the token to `0d0b…` and read it back until it says `01`.
2. To read: write a setting name plus a zero byte to `0a0b…`, then read JSON from it.
3. To change something: write JSON plus a zero byte to `0b0b…`, then read the result.
4. Subscribe to `0e0b…` for shot time and temperatures.

See `device-specs/devices/la-marzocco-espresso.yaml` for the full machine-readable spec.

## How sure are we?

- **Well supported**: characteristics, login, the JSON requests and replies (used by Home Assistant)
- **Maybe**: the service on machines with a newer radio chip. The app has `e30a7847-e12b-09a8-b04b-8e0922a9abab` for them
- **Maybe**: which firmware has the live shot characteristic
- **Unknown**: How to enter pairing mode on each model.
- **Unknown**: The older characteristics 03 to 09.
- **Not tested**: none of this was run on a device by this project.

## References

- [zweckj/pylamarzocco](https://github.com/zweckj/pylamarzocco)
