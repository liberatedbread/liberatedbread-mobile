# DiFluid R2 Extract

> **Status**: Spec available, untested
> **Protocol**: BLE GATT
> **Manufacturer**: DiFluid (active)

## Overview

A coffee refractometer. A local client can start a reading and get the dissolved solids (TDS) and temperatures. No account is needed.

The machine-readable spec is [`difluid-r2-extract.yaml`](https://github.com/liberatedbread/liberatedbread-protocol-specs/blob/main/device-specs/devices/difluid-r2-extract.yaml).

## Initial setup and pairing

| Property | Value |
|---|---|
| Setup required | No |
| Found by | Name containing `R2 PP`, `R2 PU`, or `DiFluid` with `R2`, then service `000000ff` |
| Pairing | None |

**Factory reset**: not known.

## Protocol summary

Service `000000ff-0000-1000-8000-00805f9b34fb`, characteristic
`0000aa01-0000-1000-8000-00805f9b34fb`.

Frame: `df df`, function, command, length, data, sum of all earlier bytes.

| Action | Frame |
|---|---|
| Use °C | `df df 01 00 01 00 c0` |
| Take a reading | `df df 03 00 00 c1` |

The first data byte of an answer says what it is.

| First data byte | Then |
|---|---|
| 0 | Status: 11 started, 0 finished |
| 1 | Prism and tank temperature, big-endian, tenths of °C |
| 2 | TDS, signed big-endian, hundredths of a percent. Then the refractive index, 4 bytes, divided by 100000 |

Command byte `fe` is an error: 3 no liquid, 4 out of range. Give up after 30 seconds.

## How sure are we?

**Fairly well supported**: one open-source client takes readings this way.

**Maybe**:

- The vendor app's second channel, `0000ff01`. It was read from the app and nobody has tried it.
- Names. The two sources look for different ones.

## References

- [reaprime](https://github.com/tadelv/reaprime)
- [User manual, FCC filing](https://fccid.co/api/files/s1/2a26idft_r102_usersmanual_6144908_c996a977ad.pdf)
- [DiFluid Microbalance](difluid-microbalance.md)
