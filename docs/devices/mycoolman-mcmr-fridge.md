# myCOOLMAN MCMR Portable Fridge

> **Status**: Spec available, untested
> **Protocol**: BLE GATT
> **Manufacturer**: myCOOLMAN (active)

## Overview

A 12/24 V portable fridge or freezer. A local client can read both temperatures and the battery voltage, set the target, and change every setting. No account is needed. The fridge shows a three-character code that goes into each command.

The machine-readable spec is [`mycoolman-mcmr-fridge.yaml`](https://github.com/liberatedbread/liberatedbread-protocol-specs/blob/main/device-specs/devices/mycoolman-mcmr-fridge.yaml).

## Initial setup and pairing

| Property | Value |
|---|---|
| Setup required | No. Turn on Bluetooth on the fridge's panel |
| Found by | Name starting `MCMR`, `CCP15R` or `CCP20R`, or holding `coolman`, then service `0000fee0` |
| Pairing | None. The code from the display |

**Factory reset**: not known.

## Protocol summary

Service `0000fee0-0000-1000-8000-00805f9b34fb`, characteristic
`0000fee1-0000-1000-8000-00805f9b34fb`.

A command is 8 bytes: `aa`, command, value, code, CRC, `55`. Code `123` is `01 23`. The CRC
is Modbus CRC-16 over the four bytes between `aa` and the CRC, high byte first.

`aa 01 00 01 23 91 41 55` asks for the status with code 123.

| Command | Value |
|---|---|
| `01` | Status |
| `02` | Power: 1 on, 0 off |
| `03` | Target, signed whole °C, -20 to 20 |
| `04` | Second zone target |
| `05` | Turbo: 1 on, 0 off |
| `07` | Battery protection: 0 low, 1 medium, 2 high |
| `08` | Display: 0 °C, 1 °F |
| `09` | Show the code: 1 |
| `0c` | Light: 0 bright, 1 dim, 2 orange |
| `0d` | Beeper: 0 on, 1 off |
| `0e` | Auto dim: 0 on, 1 off |

Status is 22 bytes: 1 power, 2 target, 3 temperature, 6 turbo, 8 battery protection,
12–13 voltage, 14 code accepted.

## How sure are we?

**Well supported**: temperature, target, power, turbo and the checksum. The integration's
author uses them on an MCMR43.

**Maybe**:

- The voltage scale. Nobody has compared it with a meter.
- Auto dim. Public captures agree with the app, but the manual says the opposite.
- Everything for the second zone. It comes from the app only.
- The value for showing the code: 1 in the app, 0 in the integration.

## References

- [mycoolman-ha](https://github.com/HeapsGoodTom/mycoolman-ha)
- [Older app source](https://github.com/luoxs/Mycoolman)
- [User manual](https://cdn.shopify.com/s/files/1/0263/7270/2256/files/UserManual-MCMR38-78_AU.pdf?v=1791941217)
