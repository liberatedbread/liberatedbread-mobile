# iHealth Wireless Scale HS3

> **Status**: Spec Available (live weight; unverified on hardware by this project)
> **Protocol**: Bluetooth Classic RFCOMM / Serial Port Profile
> **Manufacturer**: iHealth Labs / Andon Health
> **Manufacturer Status**: Active; legacy scale

## Overview

The HS3 has a small phone-direct live-weight protocol over Classic SPP. Current
and legacy openScale drivers agree on its framing and decoding. Live collection
needs no iHealth account and does not use BLE GATT.

The official manual separately documents 200 offline results uploaded after
reconnection. Neither reviewed openScale driver implements that exchange, so
this spec does not recover offline history or its original timestamps.

## Hardware and identity

| Property | Value |
|---|---|
| Model | HS3 |
| Radio | Bluetooth Classic BR/EDR, SPP |
| Name | `iHealth HS3xxxxx`; match prefix `iHealth HS3` case-insensitively |
| SDP service | `00001101-0000-1000-8000-00805f9b34fb` |
| Units | Physical kg/lb/st switch under the battery cover |
| Offline memory | 200 weight results; oldest overwritten when full |
| Historical app | iHealth MyVitals; current app support for this legacy model is unverified |

SPP is shared by many products and is not an identity signal by itself. Resolve
the RFCOMM channel through SDP after matching the Classic name.

## Setup and pairing

1. Set the physical switch to **kg**. The reviewed parser labels its output kg
   and has no unit negotiation; lb/st encoding is unknown.
2. Tap or step on the scale until `0.0` appears.
3. Enable Bluetooth and select `iHealth HS3xxxxx`. The manual's historical iOS
   flow first shows “Not Paired,” then “Connected.” It documents no universal
   numeric PIN and may take up to 30 seconds to find the scale.
4. Resolve SPP and open the RFCOMM socket. Legacy openScale uses Android's
   secure socket constructor, which can trigger pairing.
5. Read without writing. Step on the scale and wait for the reading to settle.

Modern Android/desktop pairing, Secure Simple Pairing and bond persistence need
a capture. CoreBluetooth cannot open this RFCOMM socket; the historical vendor
iOS path does not provide a third-party SPP API.

To move to another host, close the previous client, wake the scale and repeat
discovery/pairing. Remove a stale host-side Bluetooth entry if needed. No Wi-Fi
rejoin or cloud credential is involved.

**Factory reset:** unknown. The manual suggests removing and reinstalling
batteries after one minute when the scale will not turn on, but does not call
that a factory reset or say it clears history, time or bonds.

## Live-weight frame

Search the RFCOMM byte stream for this 11-byte structure:

| Offset | Length | Meaning |
|---:|---:|---|
| 0 | 4 | Header `a0 09 a6 28` |
| 4 | 5 | Opaque bytes; preserve without assigning a timestamp/user/checksum |
| 9 | 2 | Weight as two hexadecimal-digit bytes, high byte first |

The weight is **not binary `uint16`**. Format each weight byte as two uppercase
hexadecimal digits, concatenate all four digits, and place a decimal point
before the final digit:

```text
12 34 -> "1234" -> 123.4 kg
80 25 -> "8025" -> 802.5 kg (synthetic format check, outside the scale's range)
```

Require every digit to be `0`–`9`; reject a value containing `a`–`f` instead
of interpreting it as an integer. For a bounded integer implementation, with
digits `d0 d1 d2 d3`:

```text
weight_kg = (1000*d0 + 100*d1 + 10*d2 + d3) / 10
```

Assign the measurement timestamp from the host's current time. The five opaque
bytes are not a decoded timestamp. A second header, `a0 09 a6 33`, is recognized
as a time packet, but its remaining length and payload are unknown.

RFCOMM is a byte stream: one read can contain a partial frame, several frames,
or noise. Keep a persistent buffer, preserve partial headers, wait for all 11
weight bytes, and decode every complete frame in order. The independent test
transcription checks all 12 split positions plus noise/coalescing and invalid
digits in `scripts/test_ihealth_hs3_spec.py`.

Both openScale generations suppress identical weight bytes within 60 seconds.
That is client policy, not a record ID, and can discard a genuine repeated
weigh-in. Reset stream and duplicate state on disconnect.

## Offline operation and open gaps

After initial vendor time synchronization, the scale can store 200 results
while disconnected and upload them later. The following still need captures:

- history request/response, original timestamps, ordering and completion;
- the five opaque weight bytes and full `a0 09 a6 33` time exchange;
- modern SDP/RFCOMM pairing and bonding;
- lb/st wire encoding;
- error, low-battery and overload records.

Do not send guessed history or erase commands.

## References

- [Official HS3 owner's manual](https://support.ihealthlabs.com/hc/article_attachments/46169033254541)
- [iHealth scale-manual index](https://support.ihealthlabs.com/hc/en-us/articles/8161778274317-Scale-Manuals)
- [openScale supported scales](https://github.com/oliexdev/openScale/wiki/Supported-scales-in-openScale)
- [Current openScale HS3 implementation](https://github.com/oliexdev/openScale/blob/35a67c7eea706d0c0cbd6a48b98f7b352960d0a1/android_app/app/src/main/java/com/health/openscale/core/bluetooth/scales/IHealthHS3Handler.kt)
- [Legacy openScale HS3 implementation](https://github.com/oliexdev/openScale/blob/8e55baf73286090c81f389b074200242c79cb3a5/android_app/app/src/main/java/com/health/openscale/core/bluetooth/BluetoothIhealthHS3.java)

The complete machine-readable spec is
`device-specs/devices/ihealth-hs3.yaml`.
