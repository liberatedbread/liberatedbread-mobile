# Nuheara IQbuds, IQbuds Boost and IQbuds2 MAX

> **Status**: Spec Available (untested)
> **Protocol**: Bluetooth Classic (RFCOMM, Qualcomm GAIA)
> **Manufacturer**: Nuheara
> **Manufacturer Status**: Unsupported

## Overview

Earbuds that let the outside world through and adjust it to the wearer's hearing. Nuheara
went into administration in 2024. Orecchio bought the brand in December 2026; whether it
will look after these models is not clear.

The control channel is Bluetooth Classic, so iPhones cannot open it without the vendor's
app.

The facts come from reading the Android app. This project has not tried them on a device.

Machine-readable spec: `device-specs/devices/nuheara-iqbuds.yaml`. Where this page and the spec
disagree, the spec wins.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes, ordinary headphone pairing |
| Method | `bt_classic_pairing` |
| Advertised name | `IQbuds…` |
| Passphrase protection | not_applicable (no network) |
| Confidence | low (app review only) |

## Pairing

| Property | Value |
|----------|-------|
| Pairing required | Yes |
| Bonding | `required` |

## Messages

Open the RFCOMM service `00001107-d102-11e1-9b23-00025b00a5a5`. A message is
`ff 01 00 <length> 04 3a <command>` and then the data. The answer has the same command with
`0x8000` added, and its first data byte is `00` for success.

Battery: send `ff 01 00 00 04 3a 02 01`. The answer `ff 01 00 02 04 3a 82 01 00 4b` is 75
percent.

| Command | Reads |
|---|---|
| `0100` | Protocol version. Ask this first |
| `0105`, `0106` | Serial numbers |
| `0201` | Battery |
| `0303` | Sound profile in use |
| `0305` | World volume, speech balance, focus, noise cancelling |
| `0307` | Equalizer, 11 bands |

!!! warning "Reading only"
    These earbuds amplify sound for the wearer's hearing. The spec names the commands that
    change sound or play test tones so that a client can avoid them.

## References

- Research note: `research-notes/nuheara-iqbuds.md`, with the app version and its hash
