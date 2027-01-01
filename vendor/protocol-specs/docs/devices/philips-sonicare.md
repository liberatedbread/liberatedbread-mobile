# Philips Sonicare Bluetooth Toothbrushes

> **Status**: Spec Available (unverified)
> **Protocol**: BLE (two different vendor protocols)
> **Manufacturer**: Philips
> **Manufacturer Status**: Active — protocol closed, Sonicare app in the stores

## Overview

Two BLE protocols are sold under the Sonicare name.

- **Classic**: DiamondClean Smart, ExpertClean, Prestige and Sonicare for
  Kids. Each value has its own GATT characteristic.
- **Condor**: Series 7100 (HX742X). One service carries framed JSON
  messages. It has no Classic services and no standard Battery service.

Both report the battery, the handle state, the brushing time, the mode, the
intensity and the brush-head wear. No account is needed for local access.

## Hardware

| Property | Value |
|----------|-------|
| Radio | Bluetooth LE |
| Company ID | `0x01DD` (Philips, shared with other products) |
| FCC IDs | `2ADZNHX999` (9900 Prestige, 2021), `2ADZNHX991` (DiamondClean series) |

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Depends on the model: some need a Bluetooth bond |
| Method | `ble_direct` |
| Advertised | Name `Philips Sonicare` or `Philips OHC` |
| Passphrase protection | not_applicable |
| Confidence | medium |

Close the official app first. Lift the handle off the charger and switch it
on briefly. It does not answer while it is charging.

**Factory reset**: unknown.

## Pairing

| Property | Value |
|----------|-------|
| Pairing required | Model dependent |
| Read without a bond | HX992X, Kids HX6340 |
| May need a bond | ExpertClean, HX991M, Prestige, 7100 |
| One central at a time | Yes |

Some 7100 handles change their Bluetooth address every 15 to 20 seconds.
Only a host that kept the bond can recognise them again.

## Protocol Summary

### Classic

The UUIDs are `477ea600-a260-11e4-ae37-0002a5d5XXXX`. Values are
little-endian.

| Suffix | Value |
|--------|-------|
| `4010` | Handle state: 0 off, 1 standby, 2 running, 3 charging, 4 shutting down |
| `4040` | Total motor runtime, u32 seconds |
| `4080` | Mode index, **different list per model** |
| `4082` | Brushing state: 0 off, 1 brushing, 2 paused, 3 complete, 4 aborted |
| `4090` / `4091` | Brushing time / routine length, u16 seconds |
| `40b0` | Intensity: 0 low, 1 medium, 2 high |
| `40d0` / `40d2` | Latest stored session / number stored, u16 |
| `4120` / `4130` | Sensor enable bits / sensor stream |
| `4220` | Brush-head family |
| `4280` / `4290` | Brush-head limit / usage, u16 |
| `4310` / `4320` | Error values, u32 |
| `4420` | Settings bits, u32 (Prestige only for writes) |

To read a stored session, write its ID to `40e0`, `0` to `40d5` and `0` to
`4110`. Collect `4100` until `4110` notifies `0` (complete) or `1` (partial).
After a timeout, write `2` to `4110`.

### Condor

A message is `fe ff`, a type byte, a big-endian u16 length and a payload. Each
GATT write adds one leading byte with a 6-bit sequence number, and both sides
acknowledge every chunk. The setup order matters, because subscribing too
early can drop the connection. The spec's `protocol_details.condor` lists the
order, the message types and the JSON ports.

See `device-specs/devices/philips-sonicare.yaml` for the full
machine-readable spec.

## How sure are we?

- **Well supported**: the values in the table above and the Condor reads. The
  open integration's tests decode recordings from real handles. This project
  has not repeated them.
- **Depends on the model**: the mode number. Index 1 is White+ on one handle
  and Gum Health on another. Show an unmapped value as a number.
- **Sources disagree**: an older library uses 16 bits for the runtime and the
  error values, and a table in the newer project calls `0` on `4110` "stop".
  The spec follows the newer, tested code and records both.
- **Probably**: writing the intensity. The code has the write, but the same
  project does not list that characteristic as writable. It is marked
  `hypothesis`, and no control is bound to it.
- **Unknown**: error codes, sensor units, and what happens if you write the
  handle state.

## References

- [mtheli/philips_sonicare_ble](https://github.com/mtheli/philips_sonicare_ble)
- [joushx/python-sonicare](https://github.com/joushx/python-sonicare)
- [Philips 6500/7100 manual (PDF)](https://www.documents.philips.com/assets/20240709/ecf56bd5fd7c45a291a1b1a8014db35a.pdf)
