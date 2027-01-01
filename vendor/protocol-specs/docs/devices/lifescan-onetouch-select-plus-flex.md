# OneTouch Select Plus Flex Blood Glucose Meter

> **Status**: Spec Available (unverified)
> **Protocol**: BLE (LifeScan service, read stored results)
> **Manufacturer**: LifeScan
> **Manufacturer Status**: Active — protocol closed, OneTouch Reveal app in the stores

## Overview

The Select Plus Flex stores fingerstick glucose readings and syncs them over
Bluetooth LE. A local client can read the clock, the low and high range
limits, the number of stored readings and each reading. It uses a LifeScan
service, not the standard Bluetooth Glucose Profile (`0x1808`).

!!! warning "Medical device"
    Synced readings are a log. Never use them to decide an insulin or other
    medication dose. The record has no unit flag that is understood, so
    compare one reading with the meter's own screen before you trust the
    unit.

## Hardware

| Property | Value |
|----------|-------|
| Model | OneTouch Select Plus Flex |
| Radio | Bluetooth LE, about 8 m range per the booklet |
| FCC ID | `2ACT5-G` |

Other OneTouch Bluetooth meters may share this service. No source here shows
that they do.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No, apart from a Bluetooth bond |
| Method | `ble_direct` |
| Advertised | Name `OneTouch ` plus the last four serial characters |
| Passphrase protection | not_applicable |
| Confidence | medium |

**Factory reset**: unknown. No reset step is recorded.

## Pairing

| Property | Value |
|----------|-------|
| Pairing required | Yes |
| Security mode | `passkey_entry` |
| Bonding | `required` |
| PIN | Six digits, shown on the meter |
| Several phones | Reported to work |

## Protocol Summary

### BLE Services

| UUID | Name | Properties |
|------|------|-----------|
| `af9df7a1-e595-11e3-96b4-0002a5d5c51b` | Meter service | |
| `af9df7a2-e595-11e3-96b4-0002a5d5c51b` | Request | write |
| `af9df7a3-e595-11e3-96b4-0002a5d5c51b` | Reply | notify |

### Frame

```
chunk | 02 | length u16 LE | type | payload | 03 | CRC u16 LE
```

The length counts every byte except the chunk byte. The CRC is
CRC-16/CCITT-FALSE (`0x1021`, start `0xffff`) from the `02` to the `03`.

The chunk byte is the number of chunks on the first chunk, then
`0x40 | index`. After each chunk from the meter, write the single byte
`0x80 | index` to the request characteristic. Wait for the meter's own
acknowledgement before you send the next request.

### Read requests

| Frame | Reads | Reply payload |
|-------|-------|---------------|
| `01 02 09 00 04 20 02 03 f9 c3` | Clock | `06`, seconds since 2000-01-01 (u32 LE) |
| `01 02 09 00 04 27 00 03 0b 20` | Number of readings | `06`, count (u16 LE) |
| `01 02 0a 00 04 0a 02 09 03 e0 48` | Low limit | `06`, value (u32 LE) |
| `01 02 0a 00 04 0a 02 0a 03 b3 1d` | High limit | `06`, value (u32 LE) |
| `01 02 0c 00 04 31 02 00 00 00 03 a9 55` | Reading at offset 0, the newest | See below |

### Stored reading

| Payload bytes | Field |
|---------------|-------|
| 0 | `06` |
| 1–2 | Offset asked for, u16 LE |
| 3 | Unknown |
| 4–5 | Record number, u16 LE |
| 6–9 | Seconds since 2000-01-01, u32 LE |
| 10–11 | Glucose value, u16 LE |
| 12–16 | Unknown |

The spec binds no entities. Replies are checksummed, chunked messages that
all arrive on one characteristic, so a client has to decode them itself.
`tests/test_lifescan_onetouch_select_plus_flex_spec.py` checks every frame
and both published records.

See `device-specs/devices/lifescan-onetouch-select-plus-flex.yaml` for the
full machine-readable spec.

## How sure are we?

- **Well supported**: the name, UUIDs, frame, CRC, acknowledgements and read
  requests. They come from Gadgetbridge's code and its unit-test frames. This
  project has not replayed them.
- **Disputed**: the unit. Gadgetbridge stores mg/dL. The European booklet
  describes a meter that displays mmol/L.
- **Probably does not work**: writing the clock or the range limits. The
  frames exist in the open client, with a note that the meter ignores them.
  They are marked `hypothesis` and no control is bound to them.
- **Unknown**: six bytes of each record, which could hold a meal tag or a
  control-solution flag.

## References

- [Gadgetbridge: LifeScan blood glucose meters](https://gadgetbridge.org/gadgets/blood-monitors/lifescan/)
- [OneTouch Select Plus Flex owner's booklet](https://www.myonetouch.co.uk/document/en/1555/onetouch-select-plus-flex-owners-booklet)
