# Danfoss Eco Bluetooth Radiator Thermostat

> **Status**: Spec Available (unverified)
> **Protocol**: BLE (XXTEA encrypted)
> **Manufacturer**: Danfoss A/S
> **Manufacturer Status**: Active

## Overview

A battery thermostat head for a radiator valve (order codes 014G1001 and
014G1115). Any BLE central can read and set it directly. There is no hub, and
control needs no account. Danfoss publishes the Bluetooth API.

The valve sends no notifications, so a client polls. Danfoss advises fewer than
10 connections a day, at up to 2 seconds each, to save the batteries.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No network; press the button once to read the secret key |
| Method | `ble_direct` |
| Advertised | Name `status;address;eTRV` |
| Passphrase protection | not_applicable |
| Confidence | high |

1. Press the valve's button briefly.
2. Connect and write the PIN (default 0000).
3. Read the 16-byte secret key straight away, and keep it.
4. Set the clock, then read the settings.

**Factory reset**: remove one battery, hold the button while putting it back,
and keep holding for about 3 seconds until the display goes blank. Read the key
again afterwards.

## Pairing

| Property | Value |
|----------|-------|
| Pairing required | Yes, once, to read the key |
| Security mode | `app_layer` |
| Bonding | `none` |
| PIN | 0000 by default; written at the start of every connection |
| Confidence | medium |

## Protocol Summary

The service is `10020000-2749-0001-0000-00805f9b042f`. Characteristics differ
only in the last two digits of the first group.

| Characteristic | Use | Encrypted |
|----------------|-----|-----------|
| `10020001` | PIN, big-endian uint32 | No |
| `10020002` | Change PIN (advanced) | Yes |
| `10020003` | Settings, 14 bytes (written whole, advanced) | Yes |
| `10020005` | Target and room temperature | Yes |
| `10020006` | Name | Yes |
| `10020007` | Restart into the bootloader (advanced) | Token |
| `10020008` | Clock and UTC offset | Yes |
| `10020009` | Faults E1 to E15 | Yes |
| `1002000a` | Language | Yes |
| `1002000b` | Secret key, in setup mode only | No |
| `1002000d` to `1002000f` | Weekly schedule | Yes |

Temperatures are one byte, degrees C times 2. The cipher is XXTEA with
big-endian data words and little-endian key words, zero-padded to at least 8
bytes. It has no nonce and no integrity check. With the invented key
`000102…0f`, setting 21.0 °C sends `f369a5d0c8fd50d6`.

`tests/test_danfoss_eco_ble_spec.py` checks the cipher vectors.

## How sure are we?

**Well supported.** The service, PIN, key, cipher, temperatures, clock and
schedule. The vendor paper, the vendor app's code and five community clients
agree, and published ciphertexts from a real valve decrypt with this cipher.

**Maybe.**

- Clearing faults by writing zero is from the app and one community client, not
  the vendor paper.
- Modes 3, 4 and 5 are from the app only. The paper calls 4 reserved.
- The key window is 0.5 s in the paper and "a few seconds" in community notes.
- A second name part starting with `00` probably means bootloader mode.
- Some examples in the vendor paper do not fit the times-2 temperature rule. We
  follow the layouts and the working clients.
- The firmware update steps come from the app's code only.

Nothing here has been run against a valve by this project.

See `device-specs/devices/danfoss-eco-ble.yaml` for the full spec.

## References

- [Danfoss Eco Bluetooth API (PDF)](https://assets.danfoss.com/documents/530431/AM537459627139en-000101.pdf)
- [Danfoss Eco instructions (PDF)](https://assets.danfoss.com/documents/196790/AN235786405824en-010201.pdf)
- [Clap404/ha-danfoss-eco](https://github.com/Clap404/ha-danfoss-eco)
- [AdamStrojek/libetrv](https://github.com/AdamStrojek/libetrv)
- [dmitry-cherkas/esphome-danfoss-eco](https://github.com/dmitry-cherkas/esphome-danfoss-eco)
- [dsltip/Danfoss-BLE](https://github.com/dsltip/Danfoss-BLE)
